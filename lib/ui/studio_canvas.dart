import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../exporters/brother_palette.dart';
import '../exporters/thread_charts.dart';
import '../l10n/app_strings.dart';
import '../src/rust/geom/lettering.dart';
import '../src/rust/model/element.dart';
import '../src/rust/model/geometry.dart';
import '../src/rust/model/stitch_plan.dart';
import '../studio/bezier_path.dart';
import '../studio/snap_engine.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import '../studio/text_lettering.dart';
import 'app_settings.dart';
import 'sequence_panel.dart';

/// View controller exposing viewport zoom, pan, and live cursor mm coordinates
/// to the Top Bar, Left Tool Rail, and Bottom Status Bar.
class StudioCanvasController extends ChangeNotifier {
  double _zoom = 1.0;
  Offset _panPx = Offset.zero;

  /// Separate notifier so mouse hover only repaints the thin rulers and
  /// status bar readout instead of the entire stitch canvas.
  final ValueNotifier<Offset?> cursorMmNotifier = ValueNotifier<Offset?>(null);

  double get zoom => _zoom;
  Offset get panPx => _panPx;
  Offset? get cursorMm => cursorMmNotifier.value;

  void zoomBy(double factor, {Offset? anchorPx, Size? viewportSize}) {
    final nextZoom = (_zoom * factor).clamp(0.25, 20.0);
    if ((nextZoom - _zoom).abs() < 1e-4) return;
    if (anchorPx != null && viewportSize != null && !viewportSize.isEmpty) {
      final center = Offset(viewportSize.width * 0.5, viewportSize.height * 0.5);
      final rel = anchorPx - center - _panPx;
      final ratio = nextZoom / _zoom;
      _panPx = anchorPx - center - rel * ratio;
    }
    _zoom = nextZoom;
    notifyListeners();
  }

  void zoomIn() => zoomBy(1.25);
  void zoomOut() => zoomBy(1.0 / 1.25);

  void fitHoop() {
    _zoom = 1.0;
    _panPx = Offset.zero;
    notifyListeners();
  }

  void panBy(Offset deltaPx) {
    _panPx += deltaPx;
    notifyListeners();
  }

  void setCursorMm(Offset? mm) {
    if (cursorMmNotifier.value == mm) return;
    cursorMmNotifier.value = mm;
  }

  @override
  void dispose() {
    cursorMmNotifier.dispose();
    super.dispose();
  }
}

class _TravelOverlaySegment {
  const _TravelOverlaySegment({
    required this.x0,
    required this.y0,
    required this.x1,
    required this.y1,
    required this.isTrim,
  });

  final double x0;
  final double y0;
  final double x1;
  final double y1;
  final bool isTrim;
}

void _appendDashedMmSegmentStatic(
  Path path,
  double x0,
  double y0,
  double x1,
  double y1, {
  double dash = 1.1,
  double gap = 0.7,
}) {
  final dx = x1 - x0;
  final dy = y1 - y0;
  final total = math.sqrt(dx * dx + dy * dy);
  if (total < 0.2) return;
  final ux = dx / total;
  final uy = dy / total;
  var d = 0.0;
  while (d < total) {
    final end = math.min(total, d + dash);
    path.moveTo(x0 + ux * d, y0 + uy * d);
    path.lineTo(x0 + ux * end, y0 + uy * end);
    d += dash + gap;
  }
}

/// Draws Jump (electric cyan) and Trim (vivid magenta) travel lines in a top
/// overlay pass with a dark casing/halo underneath and crisp endpoint/trim
/// markers so they stay clearly legible over dense dark stitches.
void _paintHighContrastTravelOverlay(
  Canvas canvas,
  List<_TravelOverlaySegment> segments,
) {
  if (segments.isEmpty) return;

  final haloPath = Path();
  final jumpPath = Path();
  final trimPath = Path();

  for (final seg in segments) {
    _appendDashedMmSegmentStatic(haloPath, seg.x0, seg.y0, seg.x1, seg.y1);
    _appendDashedMmSegmentStatic(
      seg.isTrim ? trimPath : jumpPath,
      seg.x0,
      seg.y0,
      seg.x1,
      seg.y1,
    );
  }

  // Dark casing/halo underneath both jump and trim dashed lines.
  canvas.drawPath(
    haloPath,
    Paint()
      ..color = const Color(0xD9090D16)
      ..strokeWidth = 0.44
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke,
  );
  // Vivid electric cyan dashed lines for Jump moves (cmd == 1).
  canvas.drawPath(
    jumpPath,
    Paint()
      ..color = const Color(0xFF00E5FF)
      ..strokeWidth = 0.24
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke,
  );
  // Vivid magenta dashed lines for Trim moves (cmd == 2).
  canvas.drawPath(
    trimPath,
    Paint()
      ..color = const Color(0xFFFF2AD4)
      ..strokeWidth = 0.24
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke,
  );

  // Crisp small endpoint / trim markers.
  final markerHalo = Paint()
    ..color = const Color(0xD9090D16)
    ..style = PaintingStyle.fill;
  final jumpDot = Paint()
    ..color = const Color(0xFF00E5FF)
    ..style = PaintingStyle.fill;
  final trimFill = Paint()
    ..color = const Color(0xFFFF2AD4)
    ..style = PaintingStyle.fill;
  final trimCrossHalo = Paint()
    ..color = const Color(0xD9090D16)
    ..strokeWidth = 0.26
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;
  final trimCross = Paint()
    ..color = const Color(0xFFFF2AD4)
    ..strokeWidth = 0.14
    ..strokeCap = StrokeCap.round
    ..style = PaintingStyle.stroke;

  for (final seg in segments) {
    if (seg.isTrim) {
      // Small dark-haloed magenta diamond + cross marker at trim endpoints.
      for (final (mx, my) in [(seg.x0, seg.y0), (seg.x1, seg.y1)]) {
        const half = 0.42;
        final haloDiamond = Path()
          ..moveTo(mx, my - half - 0.10)
          ..lineTo(mx + half + 0.10, my)
          ..lineTo(mx, my + half + 0.10)
          ..lineTo(mx - half - 0.10, my)
          ..close();
        final diamond = Path()
          ..moveTo(mx, my - half)
          ..lineTo(mx + half, my)
          ..lineTo(mx, my + half)
          ..lineTo(mx - half, my)
          ..close();
        canvas.drawPath(haloDiamond, markerHalo);
        canvas.drawPath(diamond, trimFill);
        canvas.drawLine(
          Offset(mx - 0.24, my - 0.24),
          Offset(mx + 0.24, my + 0.24),
          trimCrossHalo,
        );
        canvas.drawLine(
          Offset(mx - 0.24, my + 0.24),
          Offset(mx + 0.24, my - 0.24),
          trimCrossHalo,
        );
        canvas.drawLine(
          Offset(mx - 0.24, my - 0.24),
          Offset(mx + 0.24, my + 0.24),
          trimCross,
        );
        canvas.drawLine(
          Offset(mx - 0.24, my + 0.24),
          Offset(mx + 0.24, my - 0.24),
          trimCross,
        );
      }
    } else {
      for (final (mx, my) in [(seg.x0, seg.y0), (seg.x1, seg.y1)]) {
        canvas.drawCircle(Offset(mx, my), 0.36, markerHalo);
        canvas.drawCircle(Offset(mx, my), 0.26, jumpDot);
      }
    }
  }
}

/// Center Infinite Millimeter Hoop Canvas rendering rulers, grid, machine hoop,
/// and cached `ui.Picture` TrueView / flat stitches directly from Rust's packed
/// `StitchPlan` (`coordsMm` / `commands`).
class _SelectionBoxHandleSet {
  const _SelectionBoxHandleSet({
    required this.rect,
    required this.nw,
    required this.ne,
    required this.se,
    required this.sw,
    required this.topMid,
    required this.rotateKnob,
    required this.boundsDesignMm,
  });

  final Rect rect;
  final Offset nw;
  final Offset ne;
  final Offset se;
  final Offset sw;
  final Offset topMid;
  final Offset rotateKnob;
  final Bounds2D boundsDesignMm;
}

enum _SelectionHandleKind { nw, ne, se, sw, rotate }

class StudioCanvas extends StatefulWidget {
  const StudioCanvas({
    super.key,
    required this.controller,
    required this.canvasController,
    required this.onImportFile,
    required this.onLoadSample,
    this.onCanvasPointerDown,
  });

  final StudioController controller;
  final StudioCanvasController canvasController;
  final VoidCallback onImportFile;
  final VoidCallback onLoadSample;
  final VoidCallback? onCanvasPointerDown;

  @override
  State<StudioCanvas> createState() => _StudioCanvasState();
}

class _StudioCanvasState extends State<StudioCanvas> {
  static const double _topRulerHeight = 22.0;
  static const double _leftRulerWidth = 26.0;
  static const double _eraserScreenRadiusPx = 14.0;

  ui.Image? _cachedStitchImage;
  Rect? _cachedImageBoundsMm;
  StitchPlan? _cachedPlan;
  bool? _cachedTrueView;
  bool? _cachedShowJumps;
  bool? _cachedShowDrops;
  bool? _cachedLightFabric;

  bool _isPanning = false;
  bool _isRightButtonDown = false;
  bool _rightDragged = false;
  Offset? _rightDownLocal;
  Offset? _rightDownGlobal;
  bool _isDraggingDesign = false;
  bool _dragMovedDesign = false;
  bool _isDraggingNode = false;
  bool _nodeDragStarted = false;
  Offset? _nodeDownLocal;
  NodeHandleRef? _activeNodeHandle;
  NodeHandleRef? _hoveredNodeHandle;
  SegmentInsertTarget? _hoveredSegmentTarget;
  DateTime? _lastNodeTapTime;
  Offset? _lastNodeTapScreen;
  Offset? _lastPanPointer;
  Offset? _boxStartLocal;
  Offset? _boxCurrentLocal;
  Offset? _eraserHoverLocal;
  Offset? _lastEraserDesignMm;
  Offset? _lastSelectDragDesignMm;
  Offset? _drawHoverDesignMm;
  DateTime? _lastDrawTapTime;
  Offset? _lastDrawTapScreen;
  Offset? _shapeStartDesignMm;
  Offset? _shapeCurrentDesignMm;
  Offset? _knifeStartDesignMm;
  Offset? _knifeCurrentDesignMm;
  List<Offset> _pencilStrokeDesignMm = const [];
  bool _pencilNearClose = false;
  List<Offset> _pathEraserStrokeDesignMm = const [];
  Offset? _pathEraserHoverLocal;
  bool _isDraggingBezierHandle = false;
  Offset? _bezierDownLocal;
  bool _isHoveringBezierClose = false;
  bool _isDraggingAngleGizmo = false;
  String? _angleGizmoObjectId;
  Point2D? _angleGizmoCenterDesignMm;
  _SelectionHandleKind? _activeSelectionHandle;
  Bounds2D? _handleDragStartBoundsDesignMm;
  Point2D? _handleDragPivotDesignMm;
  double _handleStartAngleRad = 0.0;
  double _handleLiveScaleX = 1.0;
  double _handleLiveScaleY = 1.0;
  double _handleLiveAngleDeg = 0.0;
  String? _handlePreviewLabel;
  bool _textDialogOpen = false;
  bool _suppressNextCanvasPointerDown = false;
  List<SmartGuideLine> _activeSmartGuides = const [];
  Point2D? _activeSnapIndicatorDesignMm;
  bool _isTranslatingSelected = false;
  Bounds2D? _dragStartMovingBoundsHoopMm;
  List<Bounds2D> _dragOtherBoundsHoopMm = const [];
  Offset _dragRawAccumMm = Offset.zero;
  Offset _dragAppliedMm = Offset.zero;
  Offset? _dragStartPointerLocal;
  String? _dragRulerGuideId;
  ({String objectId, int segmentIndex, double t})? _activeBezierSegDrag;
  Offset? _lastBezierSegMm;

  @override
  void dispose() {
    _cachedStitchImage?.dispose();
    _cachedStitchImage = null;
    _cachedImageBoundsMm = null;
    super.dispose();
  }

  void _ensureStitchImageCache() {
    final c = widget.controller;
    final plan = c.stitchPlan;
    final needsRebuild = !identical(_cachedPlan, plan) ||
        _cachedTrueView != c.trueView ||
        _cachedShowJumps != c.showJumps ||
        _cachedShowDrops != c.showNeedleDrops ||
        _cachedLightFabric != c.lightFabric;

    if (!needsRebuild) return;

    _cachedStitchImage?.dispose();
    _cachedStitchImage = null;
    _cachedImageBoundsMm = null;
    _cachedPlan = plan;
    _cachedTrueView = c.trueView;
    _cachedShowJumps = c.showJumps;
    _cachedShowDrops = c.showNeedleDrops;
    _cachedLightFabric = c.lightFabric;

    if (plan == null || plan.blocks.isEmpty) return;

    final b = plan.bounds;
    if (b.maxX <= b.minX && b.maxY <= b.minY) return;

    const padMm = 1.0;
    final boundsMm = Rect.fromLTRB(
      b.minX - padMm,
      b.minY - padMm,
      b.maxX + padMm,
      b.maxY + padMm,
    );
    final wMm = math.max(1.0, boundsMm.width);
    final hMm = math.max(1.0, boundsMm.height);
    final maxDimMm = math.max(wMm, hMm);

    // High-DPI design-space texture capped at 2048 px on the longest side.
    final texScale = math.min(16.0, 2048.0 / maxDimMm);
    final texW = (wMm * texScale).ceil().clamp(64, 2048);
    final texH = (hMm * texScale).ceil().clamp(64, 2048);
    final actualScale = math.min(texW / wMm, texH / hMm);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(actualScale, actualScale);
    canvas.translate(-boundsMm.left, -boundsMm.top);
    _recordStitchPlan(
      canvas,
      plan,
      trueView: c.trueView,
      showJumps: c.showJumps,
      showNeedleDrops: c.showNeedleDrops,
      lightFabric: c.lightFabric,
    );
    final picture = recorder.endRecording();
    final baked = picture.toImageSync(texW, texH);
    picture.dispose();

    _cachedStitchImage = baked;
    _cachedImageBoundsMm = boundsMm;
  }

  void _recordStitchPlan(
    Canvas canvas,
    StitchPlan plan, {
    required bool trueView,
    required bool showJumps,
    required bool showNeedleDrops,
    required bool lightFabric,
  }) {
    final needlePaint = Paint()
      ..color = (lightFabric ? Colors.black : Colors.white)
          .withValues(alpha: 0.65)
      ..strokeWidth = 0.24
      ..strokeCap = StrokeCap.round;

    final travelSegments = showJumps ? <_TravelOverlaySegment>[] : null;

    for (final block in plan.blocks) {
      final coords = block.coordsMm;
      final cmds = block.commands;
      final count = math.min(cmds.length, coords.length ~/ 2);
      if (count == 0) continue;

      final baseColor = Color.fromARGB(
        255,
        block.colorR,
        block.colorG,
        block.colorB,
      );
      final hsl = HSLColor.fromColor(baseColor);
      final underlayPath = Path();
      final bodyPath = Path();
      final shadowPath = Path();
      final sheenPath = Path();
      final needleCoords = showNeedleDrops ? <double>[] : null;

      bool hasPrev = false;
      double prevX = 0.0;
      double prevY = 0.0;

      for (var i = 0; i < count; i++) {
        final x = coords[2 * i];
        final y = coords[2 * i + 1];
        final cmd = cmds[i];

        if (cmd == 0 || cmd == 3) {
          final isUnderlay = cmd == 3;
          if (hasPrev) {
            if (isUnderlay) {
              underlayPath.moveTo(prevX, prevY);
              underlayPath.lineTo(x, y);
            } else {
              bodyPath.moveTo(prevX, prevY);
              bodyPath.lineTo(x, y);
              if (trueView) {
                shadowPath.moveTo(prevX + 0.03, prevY + 0.05);
                shadowPath.lineTo(x + 0.03, y + 0.05);
                final dx = x - prevX;
                final dy = y - prevY;
                sheenPath.moveTo(prevX + dx * 0.18, prevY + dy * 0.18);
                sheenPath.lineTo(prevX + dx * 0.82, prevY + dy * 0.82);
              }
            }
          }
          if (needleCoords != null && !isUnderlay) {
            needleCoords.add(x);
            needleCoords.add(y);
          }
        } else if (travelSegments != null && hasPrev) {
          // Jump (1) or Trim (2) collected for top overlay pass.
          travelSegments.add(
            _TravelOverlaySegment(
              x0: prevX,
              y0: prevY,
              x1: x,
              y1: y,
              isTrim: cmd == 2,
            ),
          );
        }

        prevX = x;
        prevY = y;
        hasPrev = true;
      }

      // Pass 1: Underlay & buried interior travel stitches
      // Hide underlay in clean TrueView mode so solid fills stay smooth without
      // a plaid grid; keep visible in Stitch/Flat and Needle Drop modes.
      if (!trueView || showNeedleDrops) {
        final underlayColor = hsl
            .withLightness((hsl.lightness - 0.18).clamp(0.0, 1.0))
            .toColor()
            .withValues(alpha: trueView ? 0.24 : 0.45);
        canvas.drawPath(
          underlayPath,
          Paint()
            ..color = underlayColor
            ..strokeWidth = 0.16
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      }

      // Pass 2: Top layer stitches
      if (trueView) {
        final shadowColor = hsl
            .withLightness((hsl.lightness - 0.24).clamp(0.0, 1.0))
            .toColor()
            .withValues(alpha: 0.36);
        final sheenColor = hsl
            .withLightness((hsl.lightness + 0.26).clamp(0.0, 1.0))
            .toColor()
            .withValues(alpha: 0.32);
        canvas.drawPath(
          shadowPath,
          Paint()
            ..color = shadowColor
            ..strokeWidth = 0.42
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
        canvas.drawPath(
          bodyPath,
          Paint()
            ..color = baseColor
            ..strokeWidth = 0.38
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
        canvas.drawPath(
          sheenPath,
          Paint()
            ..color = sheenColor
            ..strokeWidth = 0.10
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      } else {
        canvas.drawPath(
          bodyPath,
          Paint()
            ..color = baseColor
            ..strokeWidth = 0.24
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      }

      if (needleCoords != null && needleCoords.isNotEmpty) {
        canvas.drawRawPoints(
          ui.PointMode.points,
          Float32List.fromList(needleCoords),
          needlePaint,
        );
      }
    }

    // Final top overlay pass so high-contrast Jump/Trim lines stand out above
    // every dense stitch block.
    if (travelSegments != null && travelSegments.isNotEmpty) {
      _paintHighContrastTravelOverlay(canvas, travelSegments);
    }
  }

  _StudioViewport _computeViewport(Size size) {
    final c = widget.controller;
    final preset = c.machinePreset;
    final plan = c.stitchPlan;
    final hasActiveBounds = c.activeBounds.maxX > c.activeBounds.minX ||
        c.activeBounds.maxY > c.activeBounds.minY;
    final b = hasActiveBounds
        ? c.activeBounds
        : (plan != null &&
                (plan.bounds.maxX > plan.bounds.minX ||
                    plan.bounds.maxY > plan.bounds.minY)
            ? plan.bounds
            : c.activeBounds);
    final hasDesign = b.maxX > b.minX || b.maxY > b.minY;

    return _StudioViewport.compute(
      size: size,
      hoopWidthMm: preset.hoopWidthMm,
      hoopHeightMm: preset.hoopHeightMm,
      zoom: widget.canvasController.zoom,
      panPx: widget.canvasController.panPx,
      designCenterX: hasDesign ? (b.minX + b.maxX) * 0.5 : 0.0,
      designCenterY: hasDesign ? (b.minY + b.maxY) * 0.5 : 0.0,
      offsetXMm: c.offsetXMm,
      offsetYMm: c.offsetYMm,
    );
  }

  bool get _isShiftPressed =>
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.shiftLeft) ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.shiftRight);

  bool get _isAltPressed =>
      HardwareKeyboard.instance.isAltPressed ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.altLeft) ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.altRight);

  List<Point2D> _collectPointSnapCandidates({NodeHandleRef? excludeNode}) {
    final c = widget.controller;
    if (!c.snapToPoints) return const [];
    final pts = <Point2D>[
      // Hoop center (0, 0) in design-mm.
      Point2D(
        x: c.activeBounds.maxX > c.activeBounds.minX ||
                c.activeBounds.maxY > c.activeBounds.minY
            ? (c.activeBounds.minX + c.activeBounds.maxX) * 0.5 - c.offsetXMm
            : 0.0,
        y: c.activeBounds.maxX > c.activeBounds.minX ||
                c.activeBounds.maxY > c.activeBounds.minY
            ? (c.activeBounds.minY + c.activeBounds.maxY) * 0.5 - c.offsetYMm
            : 0.0,
      ),
    ];
    for (final obj in c.visibleTransformedObjects) {
      final bp = c.transformedBezierPathFor(obj.id);
      if (bp != null) {
        for (var i = 0; i < bp.anchors.length; i++) {
          if (excludeNode != null &&
              excludeNode.objectId == obj.id &&
              excludeNode.target == NodeHandleTarget.bezierAnchor &&
              excludeNode.pointIndex == i) {
            continue;
          }
          pts.add(bp.anchors[i].position);
        }
        continue;
      }
      for (var pi = 0; pi < obj.polygons.length; pi++) {
        final poly = obj.polygons[pi];
        final step = nodeDisplayStep(poly.outer.length);
        for (var i = 0; i < poly.outer.length; i += step) {
          if (excludeNode != null &&
              excludeNode.objectId == obj.id &&
              excludeNode.target == NodeHandleTarget.outer &&
              excludeNode.polygonIndex == pi &&
              excludeNode.pointIndex == i) {
            continue;
          }
          pts.add(poly.outer[i]);
        }
      }
    }
    return pts;
  }

  List<Segment2D> _collectSegmentSnapCandidates() {
    final c = widget.controller;
    if (!c.snapToSegments) return const [];
    final segs = <Segment2D>[];
    for (final obj in c.visibleTransformedObjects) {
      for (final poly in obj.polygons) {
        final ring = poly.outer;
        if (ring.length < 2) continue;
        final closed = !isOpenPolygon(poly);
        final count = closed ? ring.length : ring.length - 1;
        for (var i = 0; i < count && segs.length < 64; i++) {
          segs.add(Segment2D(ring[i], ring[(i + 1) % ring.length]));
        }
      }
    }
    return segs;
  }

  SnapResult _snapDesignOffset(
    Offset rawMm,
    _StudioViewport vp, {
    NodeHandleRef? excludeNode,
  }) {
    final c = widget.controller;
    return snapDesignPoint(
      rawDesignMm: Point2D(x: rawMm.dx, y: rawMm.dy),
      pxPerMm: vp.pxPerMm,
      snapToGrid: c.snapToGrid,
      gridSpacingMm: c.gridSpacingMm,
      snapToPoints: c.snapToPoints,
      snapToSegments: c.snapToSegments,
      bypassSnap: _isAltPressed,
      pointCandidatesDesignMm: _collectPointSnapCandidates(
        excludeNode: excludeNode,
      ),
      segmentCandidatesDesignMm: _collectSegmentSnapCandidates(),
      guideLinesHoopMm: c.guides
          .map((g) => (isHorizontal: g.isHorizontal, coordHoopMm: g.coordHoopMm))
          .toList(growable: false),
      designCenterX: vp.designCenterX,
      designCenterY: vp.designCenterY,
      offsetXMm: vp.offsetXMm,
      offsetYMm: vp.offsetYMm,
    );
  }

  Bounds2D _boundsDesignToHoop(Bounds2D b, _StudioViewport vp) => Bounds2D(
        minX: b.minX - vp.designCenterX + vp.offsetXMm,
        minY: b.minY - vp.designCenterY + vp.offsetYMm,
        maxX: b.maxX - vp.designCenterX + vp.offsetXMm,
        maxY: b.maxY - vp.designCenterY + vp.offsetYMm,
      );

  bool get _isCtrlPressed =>
      HardwareKeyboard.instance.isControlPressed ||
      HardwareKeyboard.instance.isMetaPressed ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.controlLeft) ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.controlRight) ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.metaLeft) ||
      HardwareKeyboard.instance.logicalKeysPressed
          .contains(LogicalKeyboardKey.metaRight);

  SegmentInsertTarget? _hitTestSelectedSegment(
    Offset localPos,
    _StudioViewport vp,
  ) {
    final c = widget.controller;
    if (c.selectedObjectIds.isEmpty) return null;
    final mm = vp.screenToDesignMm(localPos);
    final safePxPerMm = math.max(1e-6, vp.pxPerMm);
    return hitTestSelectedSegment(
      c.visibleTransformedObjects,
      c.selectedObjectIds,
      mm.dx,
      mm.dy,
      toleranceMm: 8.0 / safePxPerMm,
      endpointExclusionMm: 6.0 / safePxPerMm,
      lockedIds: c.lockedObjectIds,
    );
  }

  NodeHandleRef? _hitTestSelectedNode(Offset localPos, _StudioViewport vp) {
    final selectedIds = widget.controller.selectedObjectIds;
    if (selectedIds.isEmpty) return null;
    const hitRadiusPx = 10.0;
    final hitRadiusSq = hitRadiusPx * hitRadiusPx;
    NodeHandleRef? bestRef;
    var bestDistSq = hitRadiusSq;

    void checkPoint(
      Point2D pt,
      String objId,
      NodeHandleTarget target,
      int polyIdx,
      int holeIdx,
      int ptIdx,
    ) {
      final s = vp.designMmToScreen(pt.x, pt.y);
      final dx = s.dx - localPos.dx;
      final dy = s.dy - localPos.dy;
      final d2 = dx * dx + dy * dy;
      if (d2 <= bestDistSq) {
        bestDistSq = d2;
        bestRef = NodeHandleRef(
          objectId: objId,
          target: target,
          polygonIndex: polyIdx,
          holeIndex: holeIdx,
          pointIndex: ptIdx,
        );
      }
    }

    final selectedNode = widget.controller.selectedNodeHandle;
    for (final obj in widget.controller.visibleTransformedObjects) {
      if (!selectedIds.contains(obj.id)) continue;

      final bp = widget.controller.transformedBezierPathFor(obj.id);
      if (bp != null) {
        // Test handles first so they are easy to grab even when close to an anchor.
        for (var i = 0; i < bp.anchors.length; i++) {
          final a = bp.anchors[i];
          if (a.outHandle != null) {
            checkPoint(
              a.outHandle!,
              obj.id,
              NodeHandleTarget.bezierOutHandle,
              0,
              0,
              i,
            );
          }
          if (a.inHandle != null) {
            checkPoint(
              a.inHandle!,
              obj.id,
              NodeHandleTarget.bezierInHandle,
              0,
              0,
              i,
            );
          }
        }
        if (bestRef != null) return bestRef;
        for (var i = 0; i < bp.anchors.length; i++) {
          checkPoint(
            bp.anchors[i].position,
            obj.id,
            NodeHandleTarget.bezierAnchor,
            0,
            0,
            i,
          );
        }
        continue;
      }

      final sr = obj.satinRails;
      if (sr != null) {
        final stepA = nodeDisplayStep(sr.railA.length);
        for (var i = 0; i < sr.railA.length; i += stepA) {
          checkPoint(sr.railA[i], obj.id, NodeHandleTarget.railA, 0, 0, i);
        }
        if (selectedNode != null &&
            selectedNode.objectId == obj.id &&
            selectedNode.target == NodeHandleTarget.railA &&
            selectedNode.pointIndex >= 0 &&
            selectedNode.pointIndex < sr.railA.length &&
            selectedNode.pointIndex % stepA != 0) {
          checkPoint(
            sr.railA[selectedNode.pointIndex],
            obj.id,
            NodeHandleTarget.railA,
            0,
            0,
            selectedNode.pointIndex,
          );
        }
        final stepB = nodeDisplayStep(sr.railB.length);
        for (var i = 0; i < sr.railB.length; i += stepB) {
          checkPoint(sr.railB[i], obj.id, NodeHandleTarget.railB, 0, 0, i);
        }
        if (selectedNode != null &&
            selectedNode.objectId == obj.id &&
            selectedNode.target == NodeHandleTarget.railB &&
            selectedNode.pointIndex >= 0 &&
            selectedNode.pointIndex < sr.railB.length &&
            selectedNode.pointIndex % stepB != 0) {
          checkPoint(
            sr.railB[selectedNode.pointIndex],
            obj.id,
            NodeHandleTarget.railB,
            0,
            0,
            selectedNode.pointIndex,
          );
        }
      }
      for (var pi = 0; pi < obj.polygons.length; pi++) {
        final poly = obj.polygons[pi];
        final stepO = nodeDisplayStep(poly.outer.length);
        for (var i = 0; i < poly.outer.length; i += stepO) {
          checkPoint(poly.outer[i], obj.id, NodeHandleTarget.outer, pi, 0, i);
        }
        if (selectedNode != null &&
            selectedNode.objectId == obj.id &&
            selectedNode.target == NodeHandleTarget.outer &&
            selectedNode.polygonIndex == pi &&
            selectedNode.pointIndex >= 0 &&
            selectedNode.pointIndex < poly.outer.length &&
            selectedNode.pointIndex % stepO != 0) {
          checkPoint(
            poly.outer[selectedNode.pointIndex],
            obj.id,
            NodeHandleTarget.outer,
            pi,
            0,
            selectedNode.pointIndex,
          );
        }
        for (var hi = 0; hi < poly.holes.length; hi++) {
          final hole = poly.holes[hi];
          final stepH = nodeDisplayStep(hole.points.length);
          for (var i = 0; i < hole.points.length; i += stepH) {
            checkPoint(
              hole.points[i],
              obj.id,
              NodeHandleTarget.hole,
              pi,
              hi,
              i,
            );
          }
          if (selectedNode != null &&
              selectedNode.objectId == obj.id &&
              selectedNode.target == NodeHandleTarget.hole &&
              selectedNode.polygonIndex == pi &&
              selectedNode.holeIndex == hi &&
              selectedNode.pointIndex >= 0 &&
              selectedNode.pointIndex < hole.points.length &&
              selectedNode.pointIndex % stepH != 0) {
            checkPoint(
              hole.points[selectedNode.pointIndex],
              obj.id,
              NodeHandleTarget.hole,
              pi,
              hi,
              selectedNode.pointIndex,
            );
          }
        }
      }
    }
    return bestRef;
  }

  ({String objectId, Point2D center, Offset pA, Offset pB, double angleDeg})?
      _activeAngleGizmo(_StudioViewport vp) {
    final c = widget.controller;
    if (c.workspaceMode != StudioWorkspaceMode.stitch ||
        c.activeTool != StudioTool.select) {
      return null;
    }
    final item = c.singleSelectedItem;
    if (item == null || item.locked) return null;
    if (item.stitchType != StitchType.tatamiFill &&
        item.stitchType != StitchType.tatamiWithOutline) {
      return null;
    }
    final transformed = c.visibleTransformedObjects
        .where((o) => o.id == item.id)
        .firstOrNull;
    if (transformed == null) return null;
    final b = objectBounds(transformed);
    final cx = (b.minX + b.maxX) * 0.5;
    final cy = (b.minY + b.maxY) * 0.5;
    final centerPx = vp.designMmToScreen(cx, cy);
    final halfPx = (math.min(b.maxX - b.minX, b.maxY - b.minY) * vp.pxPerMm * 0.36)
        .clamp(22.0, 56.0);
    final rad = item.baseObject.params.angleDeg * math.pi / 180.0;
    final dx = math.cos(rad) * halfPx;
    final dy = math.sin(rad) * halfPx;
    return (
      objectId: item.id,
      center: Point2D(x: cx, y: cy),
      pA: Offset(centerPx.dx - dx, centerPx.dy - dy),
      pB: Offset(centerPx.dx + dx, centerPx.dy + dy),
      angleDeg: item.baseObject.params.angleDeg,
    );
  }

  Future<void> _openTextComposerDialog(Point2D originDesignMm) async {
    if (_textDialogOpen) return;
    _textDialogOpen = true;
    try {
      final s = AppSettingsScope.stringsOf(context);
      final result = await showDialog<StudioTextMeta>(
        context: context,
        builder: (ctx) => _TextComposerDialog(
          initialOrigin: originDesignMm,
          strings: s,
        ),
      );
      if (result != null && mounted) {
        await widget.controller.createTextObject(result);
      }
    } finally {
      _textDialogOpen = false;
    }
  }

  void _handlePointerDown(PointerDownEvent event, Size size) {
    if (_suppressNextCanvasPointerDown) {
      _suppressNextCanvasPointerDown = false;
      return;
    }
    widget.onCanvasPointerDown?.call();
    final vp = _computeViewport(size);
    final c = widget.controller;
    final tool = c.activeTool;

    // Right-click pans from any active tool (or opens node context menu on tap
    // without drag in Node Edit mode).
    if ((event.buttons & kSecondaryMouseButton) != 0) {
      _isRightButtonDown = true;
      _rightDragged = false;
      _rightDownLocal = event.localPosition;
      _rightDownGlobal = event.position;
      _lastPanPointer = event.localPosition;
      return;
    }

    if (event.buttons == kMiddleMouseButton || tool == StudioTool.pan) {
      _isPanning = true;
      _lastPanPointer = event.localPosition;
      setState(() {});
      return;
    }

    // Only react to primary button (or 0 for synthetic touch/test events).
    if (event.buttons != 0 && (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }

    if (c.isBezierTool) {
      final draft = c.bezierDraftAnchors;
      if (draft.isNotEmpty && c.canCloseBezier) {
        final first = draft.first.position;
        final firstScreen = vp.designMmToScreen(first.x, first.y);
        if ((event.localPosition - firstScreen).distance <= 11.0) {
          _lastDrawTapTime = null;
          _lastDrawTapScreen = null;
          _isDraggingBezierHandle = false;
          _bezierDownLocal = null;
          _isHoveringBezierClose = false;
          c.commitBezierDraft(closed: true);
          return;
        }
      }

      final now = DateTime.now();
      final isDoubleClick = _lastDrawTapTime != null &&
          _lastDrawTapScreen != null &&
          now.difference(_lastDrawTapTime!).inMilliseconds <= 320 &&
          (event.localPosition - _lastDrawTapScreen!).distance <= 8.0;
      if (isDoubleClick && c.canFinishBezierOpen) {
        _lastDrawTapTime = null;
        _lastDrawTapScreen = null;
        _isDraggingBezierHandle = false;
        _bezierDownLocal = null;
        c.commitBezierDraft(closed: false);
        return;
      }

      final rawMm = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(rawMm, vp);
      _lastDrawTapTime = now;
      _lastDrawTapScreen = event.localPosition;
      _bezierDownLocal = event.localPosition;
      _isDraggingBezierHandle = true;
      _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      c.addBezierDraftAnchor(snap.point);
      return;
    }

    if (c.isVectorShapeTool) {
      final rawMm = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(rawMm, vp);
      final mm = Offset(snap.point.x, snap.point.y);
      setState(() {
        _shapeStartDesignMm = mm;
        _shapeCurrentDesignMm = mm;
        _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      });
      return;
    }

    if (c.isDrawingTool) {
      final now = DateTime.now();
      final isDoubleClick = _lastDrawTapTime != null &&
          _lastDrawTapScreen != null &&
          now.difference(_lastDrawTapTime!).inMilliseconds <= 320 &&
          (event.localPosition - _lastDrawTapScreen!).distance <= 8.0;

      if (isDoubleClick && c.canFinishDraft) {
        _lastDrawTapTime = null;
        _lastDrawTapScreen = null;
        c.commitDraft();
        return;
      }

      // Snap-close by clicking the first draft vertex.
      final draft = c.draftPoints;
      if (draft.length >= 3 &&
          (tool == StudioTool.drawTatami || tool == StudioTool.drawRunning)) {
        final firstScreen = vp.designMmToScreen(draft.first.x, draft.first.y);
        if ((event.localPosition - firstScreen).distance <= 10.0) {
          _lastDrawTapTime = null;
          _lastDrawTapScreen = null;
          c.commitDraft(forceClosed: true);
          return;
        }
      }

      final rawMm = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(rawMm, vp);
      _lastDrawTapTime = now;
      _lastDrawTapScreen = event.localPosition;
      _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      c.addDraftPoint(snap.point);
      return;
    }

    if (tool == StudioTool.nodeEdit) {
      final nodeHit = _hitTestSelectedNode(event.localPosition, vp);
      if (nodeHit != null) {
        _lastNodeTapTime = null;
        _lastNodeTapScreen = null;
        _hoveredSegmentTarget = null;
        _isDraggingNode = true;
        _nodeDragStarted = false;
        _nodeDownLocal = event.localPosition;
        _activeNodeHandle = nodeHit;
        c.selectNodeHandle(nodeHit);
        setState(() {});
        return;
      }

      final segHit = _hitTestSelectedSegment(event.localPosition, vp);
      if (segHit != null) {
        final now = DateTime.now();
        final isDoubleClick = _lastNodeTapTime != null &&
            _lastNodeTapScreen != null &&
            now.difference(_lastNodeTapTime!).inMilliseconds <= 380 &&
            (event.localPosition - _lastNodeTapScreen!).distance <= 10.0;
        if (_isCtrlPressed || isDoubleClick) {
          c.insertNodeVertex(segHit);
          _lastNodeTapTime = null;
          _lastNodeTapScreen = null;
          _hoveredSegmentTarget = null;
          setState(() {});
          return;
        }
        _lastNodeTapTime = now;
        _lastNodeTapScreen = event.localPosition;
        c.selectNodeHandle(null);
        return;
      }

      // Direct curved Bézier segment drag in Node Edit (N) mode.
      final mmForCurve = vp.screenToDesignMm(event.localPosition);
      final curveTolMm = math.max(1.5, 10.0 / math.max(1e-6, vp.pxPerMm));
      for (final sid in c.selectedObjectIds) {
        if (c.lockedObjectIds.contains(sid)) continue;
        final bp = c.transformedBezierPathFor(sid);
        if (bp == null) continue;
        final hit = hitTestBezierSegment(
          bp,
          mmForCurve.dx,
          mmForCurve.dy,
          toleranceMm: curveTolMm,
        );
        if (hit != null) {
          _activeBezierSegDrag = (
            objectId: sid,
            segmentIndex: hit.segmentIndex,
            t: hit.t,
          );
          _lastBezierSegMm = mmForCurve;
          c.beginSegmentDrag();
          return;
        }
      }

      _lastNodeTapTime = null;
      _lastNodeTapScreen = null;
      c.selectNodeHandle(null);
      final mm = vp.screenToDesignMm(event.localPosition);
      final hitId = hitTestObjects(
        c.visibleTransformedObjects,
        mm.dx,
        mm.dy,
        toleranceMm: math.max(1.5, 8.0 / vp.pxPerMm),
      );
      c.selectObject(hitId, additive: _isShiftPressed);
      return;
    }

    if (tool == StudioTool.boxSelect) {
      setState(() {
        _boxStartLocal = event.localPosition;
        _boxCurrentLocal = event.localPosition;
      });
      return;
    }

    if (tool == StudioTool.pathEraser) {
      final mm = vp.screenToDesignMm(event.localPosition);
      setState(() {
        _pathEraserHoverLocal = event.localPosition;
        _pathEraserStrokeDesignMm = [mm];
      });
      return;
    }

    if (tool == StudioTool.drawPencil) {
      final rawMm = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(rawMm, vp);
      setState(() {
        _pencilStrokeDesignMm = [Offset(snap.point.x, snap.point.y)];
        _pencilNearClose = false;
      });
      return;
    }

    if (tool == StudioTool.eraser) {
      _eraseAt(event.localPosition, vp, connectFromLast: false);
      return;
    }

    if (tool == StudioTool.knife) {
      final rawMm = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(rawMm, vp);
      final mm = Offset(snap.point.x, snap.point.y);
      setState(() {
        _knifeStartDesignMm = mm;
        _knifeCurrentDesignMm = mm;
        _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      });
      return;
    }

    if (tool == StudioTool.drawText) {
      final mm = vp.screenToDesignMm(event.localPosition);
      _openTextComposerDialog(Point2D(x: mm.dx, y: mm.dy));
      return;
    }

    if (tool == StudioTool.eyedropper) {
      final mm = vp.screenToDesignMm(event.localPosition);
      final hitId = hitTestObjects(
        c.visibleTransformedObjects,
        mm.dx,
        mm.dy,
        toleranceMm: math.max(1.5, 8.0 / vp.pxPerMm),
      );
      if (hitId != null) {
        final res = c.sampleFromObject(hitId);
        if (res != null && mounted) {
          final s = AppSettingsScope.stringsOf(context);
          final colorLabel = res.style.swatch.brand == ThreadBrand.brother
              ? '#${res.style.swatch.code} ${res.style.swatch.name}'
              : '${res.style.swatch.code} ${res.style.swatch.name}';
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                s.eyedropperSampledMessage(colorLabel, res.appliedCount),
              ),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      }
      return;
    }

    if (tool == StudioTool.select) {
      final gizmo = _activeAngleGizmo(vp);
      if (gizmo != null) {
        if ((event.localPosition - gizmo.pA).distance <= 10.0 ||
            (event.localPosition - gizmo.pB).distance <= 10.0) {
          _isDraggingAngleGizmo = true;
          _angleGizmoObjectId = gizmo.objectId;
          _angleGizmoCenterDesignMm = gizmo.center;
          c.beginAngleEdit();
          setState(() {});
          return;
        }
      }
      final selHandles = _activeSelectionHandles(vp);
      if (selHandles != null) {
        final hitHandle = _hitTestSelectionHandle(event.localPosition, selHandles);
        if (hitHandle != null) {
          final b = selHandles.boundsDesignMm;
          final cx = (b.minX + b.maxX) * 0.5;
          final cy = (b.minY + b.maxY) * 0.5;
          final pivot = switch (hitHandle) {
            _SelectionHandleKind.nw => Point2D(x: b.maxX, y: b.maxY),
            _SelectionHandleKind.ne => Point2D(x: b.minX, y: b.maxY),
            _SelectionHandleKind.se => Point2D(x: b.minX, y: b.minY),
            _SelectionHandleKind.sw => Point2D(x: b.maxX, y: b.minY),
            _SelectionHandleKind.rotate => Point2D(x: cx, y: cy),
          };
          final startMm = vp.screenToDesignMm(event.localPosition);
          _activeSelectionHandle = hitHandle;
          _handleDragStartBoundsDesignMm = b;
          _handleDragPivotDesignMm = pivot;
          _handleStartAngleRad = math.atan2(startMm.dy - cy, startMm.dx - cx);
          _handleLiveScaleX = 1.0;
          _handleLiveScaleY = 1.0;
          _handleLiveAngleDeg = 0.0;
          _handlePreviewLabel = null;
          c.beginSelectionTransform(pivotDesignMm: pivot);
          setState(() {});
          return;
        }
      }
      _isDraggingDesign = true;
      _dragMovedDesign = false;
      _isTranslatingSelected = false;
      _lastPanPointer = event.localPosition;
      _dragStartPointerLocal = event.localPosition;
      _lastSelectDragDesignMm = vp.screenToDesignMm(event.localPosition);
    }
  }

  void _handlePointerMove(PointerMoveEvent event, Size size) {
    final vp = _computeViewport(size);
    widget.canvasController.setCursorMm(vp.screenToHoopMm(event.localPosition));

    if (_isRightButtonDown && _lastPanPointer != null) {
      if (!_rightDragged && _rightDownLocal != null) {
        if ((event.localPosition - _rightDownLocal!).distance < 4.0) {
          return;
        }
        setState(() {
          _rightDragged = true;
          _isPanning = true;
        });
      }
      widget.canvasController.panBy(event.localPosition - _lastPanPointer!);
      _lastPanPointer = event.localPosition;
      return;
    }

    if (_isPanning && _lastPanPointer != null) {
      widget.canvasController.panBy(event.localPosition - _lastPanPointer!);
      _lastPanPointer = event.localPosition;
      return;
    }

    final c = widget.controller;
    final tool = c.activeTool;

    if (_isDraggingBezierHandle && c.isBezierTool && c.isBezierDraft) {
      if (_bezierDownLocal != null &&
          (event.localPosition - _bezierDownLocal!).distance >= 3.0) {
        final mm = vp.screenToDesignMm(event.localPosition);
        c.updateLastBezierDraftHandle(
          Point2D(x: mm.dx, y: mm.dy),
          breakSymmetry: _isAltPressed,
        );
      }
      return;
    }

    if (c.isVectorShapeTool && _shapeStartDesignMm != null) {
      var curr = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(curr, vp);
      curr = Offset(snap.point.x, snap.point.y);
      if (_isShiftPressed) {
        final dx = curr.dx - _shapeStartDesignMm!.dx;
        final dy = curr.dy - _shapeStartDesignMm!.dy;
        if (c.activeTool == StudioTool.drawLine) {
          final dist = math.sqrt(dx * dx + dy * dy);
          if (dist > 1e-4) {
            final ang =
                (math.atan2(dy, dx) / (math.pi / 4)).round() * (math.pi / 4);
            curr = Offset(
              _shapeStartDesignMm!.dx + math.cos(ang) * dist,
              _shapeStartDesignMm!.dy + math.sin(ang) * dist,
            );
          }
        } else {
          final side = math.max(dx.abs(), dy.abs());
          curr = Offset(
            _shapeStartDesignMm!.dx + (dx >= 0 ? side : -side),
            _shapeStartDesignMm!.dy + (dy >= 0 ? side : -side),
          );
        }
      }
      setState(() {
        _shapeCurrentDesignMm = curr;
        _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      });
      return;
    }

    if (c.isDrawingTool) {
      final raw = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(raw, vp);
      setState(() {
        _drawHoverDesignMm = Offset(snap.point.x, snap.point.y);
        _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      });
      return;
    }

    if (_isDraggingNode && _activeNodeHandle != null) {
      if (!_nodeDragStarted && _nodeDownLocal != null) {
        if ((event.localPosition - _nodeDownLocal!).distance < 2.0) {
          return;
        }
        _nodeDragStarted = true;
        c.beginNodeDrag();
      }
      final rawMm = vp.screenToDesignMm(event.localPosition);
      final isHandle =
          _activeNodeHandle!.target == NodeHandleTarget.bezierInHandle ||
              _activeNodeHandle!.target == NodeHandleTarget.bezierOutHandle;
      final snap = isHandle
          ? SnapResult(
              point: Point2D(x: rawMm.dx, y: rawMm.dy),
              snappedX: false,
              snappedY: false,
              kind: SnapKind.none,
            )
          : _snapDesignOffset(rawMm, vp, excludeNode: _activeNodeHandle);
      setState(() {
        _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      });
      c.moveNodeVertex(
        _activeNodeHandle!,
        snap.point,
        breakSymmetry: _isAltPressed,
      );
      return;
    }

    if (tool == StudioTool.boxSelect && _boxStartLocal != null) {
      setState(() {
        _boxCurrentLocal = event.localPosition;
      });
      return;
    }

    if (tool == StudioTool.pathEraser && _pathEraserStrokeDesignMm.isNotEmpty) {
      final mm = vp.screenToDesignMm(event.localPosition);
      final last = _pathEraserStrokeDesignMm.last;
      final moved = (mm - last).distance >= 0.4;
      setState(() {
        _pathEraserHoverLocal = event.localPosition;
        if (moved) {
          _pathEraserStrokeDesignMm = [..._pathEraserStrokeDesignMm, mm];
        }
      });
      return;
    }

    if (tool == StudioTool.drawPencil && _pencilStrokeDesignMm.isNotEmpty) {
      final mm = vp.screenToDesignMm(event.localPosition);
      final last = _pencilStrokeDesignMm.last;
      final moved = (mm - last).distance >= 0.3;
      final firstPx = vp.designMmToScreen(
        _pencilStrokeDesignMm.first.dx,
        _pencilStrokeDesignMm.first.dy,
      );
      final nearClose = _pencilStrokeDesignMm.length >= 4 &&
          (event.localPosition - firstPx).distance <= 12.0;
      setState(() {
        if (moved) {
          _pencilStrokeDesignMm = [..._pencilStrokeDesignMm, mm];
        }
        _pencilNearClose = nearClose;
      });
      return;
    }

    if (tool == StudioTool.eraser) {
      setState(() => _eraserHoverLocal = event.localPosition);
      _eraseAt(event.localPosition, vp, connectFromLast: true);
      return;
    }

    if (tool == StudioTool.knife && _knifeStartDesignMm != null) {
      final rawMm = vp.screenToDesignMm(event.localPosition);
      final snap = _snapDesignOffset(rawMm, vp);
      var curr = Offset(snap.point.x, snap.point.y);
      if (_isShiftPressed) {
        final dx = curr.dx - _knifeStartDesignMm!.dx;
        final dy = curr.dy - _knifeStartDesignMm!.dy;
        final dist = math.sqrt(dx * dx + dy * dy);
        if (dist > 1e-4) {
          final snappedAngle =
              (math.atan2(dy, dx) / (math.pi / 4)).round() * (math.pi / 4);
          curr = Offset(
            _knifeStartDesignMm!.dx + math.cos(snappedAngle) * dist,
            _knifeStartDesignMm!.dy + math.sin(snappedAngle) * dist,
          );
        }
      }
      setState(() {
        _knifeCurrentDesignMm = curr;
        _activeSnapIndicatorDesignMm = snap.didSnap ? snap.point : null;
      });
      return;
    }

    if (_isDraggingAngleGizmo &&
        _angleGizmoObjectId != null &&
        _angleGizmoCenterDesignMm != null) {
      final centerPx = vp.designMmToScreen(
        _angleGizmoCenterDesignMm!.x,
        _angleGizmoCenterDesignMm!.y,
      );
      final d = event.localPosition - centerPx;
      if (d.distance >= 4.0) {
        var deg = math.atan2(d.dy, d.dx) * 180.0 / math.pi;
        if (deg < 0) deg += 180.0;
        if (deg >= 180.0) deg -= 180.0;
        c.updateObjectAngle(
          _angleGizmoObjectId!,
          deg.roundToDouble().clamp(0.0, 180.0),
          immediate: false,
          recordUndo: false,
        );
      }
      return;
    }

    if (_activeSelectionHandle != null &&
        _handleDragStartBoundsDesignMm != null &&
        _handleDragPivotDesignMm != null) {
      final currMm = vp.screenToDesignMm(event.localPosition);
      final b = _handleDragStartBoundsDesignMm!;
      final pivot = _handleDragPivotDesignMm!;
      if (_activeSelectionHandle == _SelectionHandleKind.rotate) {
        final ang = math.atan2(currMm.dy - pivot.y, currMm.dx - pivot.x);
        var deg = (ang - _handleStartAngleRad) * 180.0 / math.pi;
        if (_isShiftPressed) {
          deg = (deg / 15.0).round() * 15.0;
        }
        _handleLiveAngleDeg = deg;
        _handlePreviewLabel = '${deg.round()}°';
        c.previewSelectionRotate(angleDeg: deg);
      } else {
        final origW = math.max(0.5, b.maxX - b.minX);
        final origH = math.max(0.5, b.maxY - b.minY);
        var nextSx = ((currMm.dx - pivot.x).abs() / origW).clamp(0.05, 20.0);
        var nextSy = ((currMm.dy - pivot.y).abs() / origH).clamp(0.05, 20.0);
        if (_isShiftPressed) {
          final uniform = math.max(nextSx, nextSy);
          nextSx = uniform;
          nextSy = uniform;
        }
        _handleLiveScaleX = nextSx;
        _handleLiveScaleY = nextSy;
        _handlePreviewLabel =
            '${(origW * nextSx).toStringAsFixed(1)} × ${(origH * nextSy).toStringAsFixed(1)} mm';
        c.previewSelectionScale(scaleX: nextSx, scaleY: nextSy);
      }
      setState(() {});
      return;
    }

    if (_activeBezierSegDrag != null && _lastBezierSegMm != null) {
      final currMm = vp.screenToDesignMm(event.localPosition);
      final delta = currMm - _lastBezierSegMm!;
      _lastBezierSegMm = currMm;
      final d = _activeBezierSegDrag!;
      c.dragBezierSegment(
        d.objectId,
        segmentIndex: d.segmentIndex,
        t: d.t,
        dxDesignMm: delta.dx,
        dyDesignMm: delta.dy,
      );
      return;
    }

    if (_activeBezierSegDrag != null && _lastBezierSegMm != null) {
      final currMm = vp.screenToDesignMm(event.localPosition);
      final delta = currMm - _lastBezierSegMm!;
      _lastBezierSegMm = currMm;
      final d = _activeBezierSegDrag!;
      c.dragBezierSegment(
        d.objectId,
        segmentIndex: d.segmentIndex,
        t: d.t,
        dxDesignMm: delta.dx,
        dyDesignMm: delta.dy,
      );
      return;
    }

    if (_isDraggingDesign &&
        _lastPanPointer != null &&
        _lastSelectDragDesignMm != null) {
      final deltaPx = event.localPosition - _lastPanPointer!;
      if (!_dragMovedDesign && deltaPx.distance < 4.0) return;
      if (!_dragMovedDesign) {
        _dragMovedDesign = true;
        _dragRawAccumMm = Offset.zero;
        _dragAppliedMm = Offset.zero;

        // Check whether dragging an unlocked object (preferring already-selected
        // objects so a freshly duplicated shape grabs smoothly across its entire
        // filled body even when overlapping the original).
        final visible = c.visibleTransformedObjects;
        final startMm = vp.screenToDesignMm(_dragStartPointerLocal ?? _lastPanPointer!);
        final hitId = hitTestObjects(
          visible,
          startMm.dx,
          startMm.dy,
          toleranceMm: math.max(1.5, 8.0 / vp.pxPerMm),
          preferredIds: c.selectedObjectIds,
        );
        final lockedIds = c.lockedObjectIds;

        if (hitId != null && !lockedIds.contains(hitId)) {
          if (!c.selectedObjectIds.contains(hitId)) {
            c.selectObject(hitId, additive: _isShiftPressed, expandGroup: true);
          } else if (c.groupIdFor(hitId) != null) {
            c.expandSelectionToGroups();
          }
          final activeSelIds = c.selectedObjectIds;
          _isTranslatingSelected = true;
          final movingObjs = visible
              .where((o) => activeSelIds.contains(o.id) && !lockedIds.contains(o.id))
              .toList(growable: false);
          final otherObjs = visible
              .where((o) => !activeSelIds.contains(o.id))
              .toList(growable: false);
          _dragStartMovingBoundsHoopMm =
              _boundsDesignToHoop(computeObjectsBounds(movingObjs), vp);
          _dragOtherBoundsHoopMm = otherObjs
              .map((o) => _boundsDesignToHoop(objectBounds(o), vp))
              .toList(growable: false);
          c.beginObjectTranslate();
        } else {
          _isTranslatingSelected = false;
          final hasBounds = c.activeBounds.maxX > c.activeBounds.minX ||
              c.activeBounds.maxY > c.activeBounds.minY;
          _dragStartMovingBoundsHoopMm = hasBounds
              ? _boundsDesignToHoop(c.activeBounds, vp)
              : null;
          _dragOtherBoundsHoopMm = const [];
          c.beginDragOffset();
        }
      }

      final prev = vp.screenToHoopMm(_lastPanPointer!);
      final curr = vp.screenToHoopMm(event.localPosition);
      _dragRawAccumMm += curr - prev;
      _lastPanPointer = event.localPosition;

      var targetDelta = _dragRawAccumMm;
      var guides = const <SmartGuideLine>[];
      final startBounds = _dragStartMovingBoundsHoopMm;
      if (startBounds != null) {
        final candidateBounds = Bounds2D(
          minX: startBounds.minX + _dragRawAccumMm.dx,
          minY: startBounds.minY + _dragRawAccumMm.dy,
          maxX: startBounds.maxX + _dragRawAccumMm.dx,
          maxY: startBounds.maxY + _dragRawAccumMm.dy,
        );
        final originCenter = _isTranslatingSelected
            ? (c.translateDragOriginCenterHoopMm ??
                Point2D(
                  x: (startBounds.minX + startBounds.maxX) * 0.5,
                  y: (startBounds.minY + startBounds.maxY) * 0.5,
                ))
            : Point2D(
                x: (startBounds.minX + startBounds.maxX) * 0.5,
                y: (startBounds.minY + startBounds.maxY) * 0.5,
              );
        final snapRes = computeObjectTranslationSnap(
          movingBoundsHoopMm: candidateBounds,
          otherObjectBoundsHoopMm: _dragOtherBoundsHoopMm,
          hoopWidthMm: c.machinePreset.hoopWidthMm,
          hoopHeightMm: c.machinePreset.hoopHeightMm,
          pxPerMm: vp.pxPerMm,
          smartGuidesEnabled: c.smartGuidesEnabled,
          snapToGrid: c.snapToGrid,
          gridSpacingMm: c.gridSpacingMm,
          dragOriginCenterHoopMm: originCenter,
          guideLinesHoopMm: c.guides
              .map(
                (g) =>
                    (isHorizontal: g.isHorizontal, coordHoopMm: g.coordHoopMm),
              )
              .toList(growable: false),
          bypassSnap: _isAltPressed,
        );
        targetDelta = Offset(
          _dragRawAccumMm.dx + snapRes.dxMm,
          _dragRawAccumMm.dy + snapRes.dyMm,
        );
        guides = snapRes.guides;
      }

      final stepDelta = targetDelta - _dragAppliedMm;
      _dragAppliedMm = targetDelta;
      if (_isTranslatingSelected) {
        c.updateObjectTranslate(stepDelta.dx, stepDelta.dy);
      } else {
        c.updateDragOffset(stepDelta.dx, stepDelta.dy);
      }
      if (!listEquals(_activeSmartGuides, guides)) {
        setState(() {
          _activeSmartGuides = guides;
        });
      }
    }
  }

  Future<void> _showNodeContextMenu(
    Offset globalPosition,
    NodeHandleRef nodeRef,
  ) async {
    final c = widget.controller;
    final s = AppSettingsScope.stringsOf(context);
    final canDelete = c.canDeleteNodeVertex(nodeRef);
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;

    final chosen = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        PopupMenuItem<String>(
          value: 'break',
          enabled: c.canBreakSelectedNode(),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.call_split_rounded, size: 16),
              const SizedBox(width: 8),
              Text(
                s.nodeBreakMenuItem,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'delete',
          enabled: canDelete,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.delete_outline_rounded, size: 16),
              const SizedBox(width: 8),
              Text(
                canDelete
                    ? s.deleteNodeMenuItem
                    : s.deleteNodeMinVerticesTooltip,
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );

    if (chosen == 'break' && mounted) {
      c.breakPathAtSelectedNode();
    } else if (chosen == 'delete' && mounted) {
      c.deleteNodeVertex(nodeRef);
    }
  }

  void _handlePointerUp(PointerUpEvent event, Size size) {
    final vp = _computeViewport(size);
    final c = widget.controller;
    final tool = c.activeTool;

    if (_isRightButtonDown) {
      final wasDrag = _rightDragged;
      final downLocal = _rightDownLocal;
      final downGlobal = _rightDownGlobal;
      _isRightButtonDown = false;
      _rightDragged = false;
      final wasPanning = _isPanning;
      _isPanning = false;
      _lastPanPointer = null;
      _rightDownLocal = null;
      _rightDownGlobal = null;
      if (wasPanning) {
        setState(() {});
      }
      if (!wasDrag &&
          tool == StudioTool.nodeEdit &&
          downLocal != null &&
          downGlobal != null) {
        final nodeHit = _hitTestSelectedNode(downLocal, vp);
        if (nodeHit != null) {
          c.selectNodeHandle(nodeHit);
          _showNodeContextMenu(downGlobal, nodeHit);
        }
      }
      return;
    }

    if (_isPanning) {
      _isPanning = false;
      _lastPanPointer = null;
      setState(() {});
      return;
    }

    if (_isDraggingNode) {
      final didDrag = _nodeDragStarted;
      _isDraggingNode = false;
      _nodeDragStarted = false;
      _nodeDownLocal = null;
      _activeNodeHandle = null;
      _activeSnapIndicatorDesignMm = null;
      if (didDrag) {
        c.endNodeDrag();
      }
      setState(() {});
      return;
    }

    if (_isDraggingBezierHandle) {
      _isDraggingBezierHandle = false;
      _bezierDownLocal = null;
      return;
    }

    if (_activeBezierSegDrag != null) {
      _activeBezierSegDrag = null;
      _lastBezierSegMm = null;
      c.endSegmentDrag();
      return;
    }

    if (_shapeStartDesignMm != null && _shapeCurrentDesignMm != null) {
      final start = _shapeStartDesignMm!;
      final end = _shapeCurrentDesignMm!;
      if (tool == StudioTool.drawArc) {
        setState(() {
          _shapeStartDesignMm = null;
          _shapeCurrentDesignMm = null;
          _activeSnapIndicatorDesignMm = null;
        });
        c.commitArcPrimitive(start.dx, start.dy, end.dx, end.dy);
        return;
      }
      if (tool == StudioTool.drawSpiral) {
        setState(() {
          _shapeStartDesignMm = null;
          _shapeCurrentDesignMm = null;
          _activeSnapIndicatorDesignMm = null;
        });
        c.commitSpiralPrimitive(start.dx, start.dy, end.dx, end.dy);
        return;
      }
      if (tool == StudioTool.drawLine) {
        setState(() {
          _shapeStartDesignMm = null;
          _shapeCurrentDesignMm = null;
          _activeSnapIndicatorDesignMm = null;
        });
        c.commitLineShape(
          Point2D(x: start.dx, y: start.dy),
          Point2D(x: end.dx, y: end.dy),
        );
        return;
      }
      if (tool == StudioTool.drawRect) {
        setState(() {
          _shapeStartDesignMm = null;
          _shapeCurrentDesignMm = null;
          _activeSnapIndicatorDesignMm = null;
        });
        c.commitRectangleShape(start.dx, start.dy, end.dx, end.dy);
        return;
      }
      final w = (end.dx - start.dx).abs();
      final h = (end.dy - start.dy).abs();
      final pts = (w >= 0.5 && h >= 0.5)
          ? buildVectorPrimitiveRing(
              tool: tool,
              x0: start.dx,
              y0: start.dy,
              x1: end.dx,
              y1: end.dy,
              polygonSides: c.polygonSides,
              starMode: c.polygonStarMode,
              starInnerRatio: c.starInnerRatio,
              rectCornerRadiusMm: c.rectCornerRadiusMm,
            )
          : const <Point2D>[];
      setState(() {
        _shapeStartDesignMm = null;
        _shapeCurrentDesignMm = null;
        _activeSnapIndicatorDesignMm = null;
      });
      if (pts.length >= 3) {
        c.commitVectorShape(pts);
      }
      return;
    }

    if (tool == StudioTool.boxSelect && _boxStartLocal != null) {
      final rect = Rect.fromPoints(
        _boxStartLocal!,
        _boxCurrentLocal ?? _boxStartLocal!,
      );
      setState(() {
        _boxStartLocal = null;
        _boxCurrentLocal = null;
      });
      if (rect.width >= 4 || rect.height >= 4) {
        final a = vp.screenToDesignMm(rect.topLeft);
        final b = vp.screenToDesignMm(rect.bottomRight);
        final hits = findObjectsInBox(
          c.visibleTransformedObjects,
          a.dx,
          a.dy,
          b.dx,
          b.dy,
        );
        c.selectObjects(hits, additive: _isShiftPressed);
      }
      return;
    }

    if (tool == StudioTool.pathEraser && _pathEraserStrokeDesignMm.isNotEmpty) {
      final pts = _pathEraserStrokeDesignMm
          .map((o) => Point2D(x: o.dx, y: o.dy))
          .toList(growable: false);
      setState(() {
        _pathEraserStrokeDesignMm = const [];
      });
      c.applyPathEraserStroke(pts).then((count) {
        if (!mounted) return;
        final s = AppSettingsScope.stringsOf(context);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              count > 0
                  ? s.pathEraserSuccessMessage(count)
                  : s.pathEraserNoHitMessage,
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      });
      return;
    }

    if (tool == StudioTool.drawPencil && _pencilStrokeDesignMm.isNotEmpty) {
      final closed = _pencilNearClose && _pencilStrokeDesignMm.length >= 4;
      final pts = _pencilStrokeDesignMm
          .map((o) => Point2D(x: o.dx, y: o.dy))
          .toList(growable: false);
      setState(() {
        _pencilStrokeDesignMm = const [];
        _pencilNearClose = false;
      });
      c.commitFreehandPath(pts, closed: closed);
      return;
    }

    if (tool == StudioTool.eraser) {
      _lastEraserDesignMm = null;
      return;
    }

    if (tool == StudioTool.knife &&
        _knifeStartDesignMm != null &&
        _knifeCurrentDesignMm != null) {
      final start = _knifeStartDesignMm!;
      final end = _knifeCurrentDesignMm!;
      setState(() {
        _knifeStartDesignMm = null;
        _knifeCurrentDesignMm = null;
        _activeSnapIndicatorDesignMm = null;
      });
      if ((end - start).distance >= 0.5) {
        c
            .applyKnifeCut(
              Point2D(x: start.dx, y: start.dy),
              Point2D(x: end.dx, y: end.dy),
            )
            .then((pieces) {
          if (!mounted) return;
          final s = AppSettingsScope.stringsOf(context);
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(
                pieces > 0
                    ? s.knifeCutSuccessMessage(pieces)
                    : s.knifeCutNoHitMessage,
              ),
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 2),
            ),
          );
        });
      }
      return;
    }

    if (_isDraggingAngleGizmo) {
      _isDraggingAngleGizmo = false;
      _angleGizmoObjectId = null;
      _angleGizmoCenterDesignMm = null;
      c.endAngleEdit();
      setState(() {});
      return;
    }

    if (_activeSelectionHandle != null) {
      final handle = _activeSelectionHandle!;
      LastTransformRecord? rec;
      if (handle == _SelectionHandleKind.rotate &&
          _handleLiveAngleDeg.abs() > 0.1) {
        rec = LastTransformRecord(
          kind: LastTransformKind.rotate,
          angleDeg: _handleLiveAngleDeg,
        );
      } else if (handle != _SelectionHandleKind.rotate &&
          ((_handleLiveScaleX - 1.0).abs() > 0.01 ||
              (_handleLiveScaleY - 1.0).abs() > 0.01)) {
        rec = LastTransformRecord(
          kind: LastTransformKind.scale,
          scaleX: _handleLiveScaleX,
          scaleY: _handleLiveScaleY,
        );
      }
      _activeSelectionHandle = null;
      _handleDragStartBoundsDesignMm = null;
      _handleDragPivotDesignMm = null;
      _handlePreviewLabel = null;
      c.endSelectionTransform(record: rec);
      setState(() {});
      return;
    }

    if (_isDraggingDesign) {
      final wasDrag = _dragMovedDesign;
      final wasTranslating = _isTranslatingSelected;
      _isDraggingDesign = false;
      _dragMovedDesign = false;
      _isTranslatingSelected = false;
      _dragStartMovingBoundsHoopMm = null;
      _dragOtherBoundsHoopMm = const [];
      _dragStartPointerLocal = null;
      _lastPanPointer = null;
      _lastSelectDragDesignMm = null;
      final hadGuides = _activeSmartGuides.isNotEmpty;
      _activeSmartGuides = const [];
      if (wasDrag) {
        if (wasTranslating) {
          c.endObjectTranslate();
        } else {
          c.endDragOffset();
        }
        if (hadGuides) {
          setState(() {});
        }
      } else {
        final mm = vp.screenToDesignMm(event.localPosition);
        final hitId = hitTestObjects(
          c.visibleTransformedObjects,
          mm.dx,
          mm.dy,
          toleranceMm: math.max(1.5, 8.0 / vp.pxPerMm),
        );
        c.selectObject(hitId, additive: _isShiftPressed, expandGroup: true);
      }
      return;
    }
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    final c = widget.controller;
    if (_isDraggingNode && _nodeDragStarted) {
      c.endNodeDrag();
    }
    if (_isDraggingAngleGizmo) {
      c.endAngleEdit();
    }
    if (_activeSelectionHandle != null) {
      _activeSelectionHandle = null;
      _handleDragStartBoundsDesignMm = null;
      _handleDragPivotDesignMm = null;
      _handlePreviewLabel = null;
      c.endSelectionTransform();
    }
    if (_activeBezierSegDrag != null) {
      _activeBezierSegDrag = null;
      _lastBezierSegMm = null;
      c.endSegmentDrag();
    }

    if (_isDraggingDesign && _dragMovedDesign) {
      if (_isTranslatingSelected) {
        c.endObjectTranslate();
      } else {
        c.endDragOffset();
      }
    }
    final hadPan = _isPanning ||
        _activeSmartGuides.isNotEmpty ||
        _activeSnapIndicatorDesignMm != null;
    _isPanning = false;
    _isRightButtonDown = false;
    _rightDragged = false;
    _rightDownLocal = null;
    _rightDownGlobal = null;
    _isDraggingNode = false;
    _nodeDragStarted = false;
    _nodeDownLocal = null;
    _activeNodeHandle = null;
    _isDraggingDesign = false;
    _dragMovedDesign = false;
    _isTranslatingSelected = false;
    _dragStartMovingBoundsHoopMm = null;
    _dragOtherBoundsHoopMm = const [];
    _dragStartPointerLocal = null;
    _activeSmartGuides = const [];
    _activeSnapIndicatorDesignMm = null;
    _lastPanPointer = null;
    _lastSelectDragDesignMm = null;
    _lastEraserDesignMm = null;
    _shapeStartDesignMm = null;
    _shapeCurrentDesignMm = null;
    _knifeStartDesignMm = null;
    _knifeCurrentDesignMm = null;
    _pencilStrokeDesignMm = const [];
    _pencilNearClose = false;
    _pathEraserStrokeDesignMm = const [];
    _pathEraserHoverLocal = null;
    _isDraggingBezierHandle = false;
    _bezierDownLocal = null;
    _isDraggingAngleGizmo = false;
    _angleGizmoObjectId = null;
    _angleGizmoCenterDesignMm = null;
    if (hadPan) {
      setState(() {});
    }
  }

  void _eraseAt(
    Offset localPos,
    _StudioViewport vp, {
    required bool connectFromLast,
  }) {
    final visible = widget.controller.visibleTransformedObjects;
    if (visible.isEmpty) return;

    final currMm = vp.screenToDesignMm(localPos);
    final radiusMm = _eraserScreenRadiusPx / math.max(1e-6, vp.pxPerMm);
    final touched = <String>{
      ...findObjectsTouchedByBrush(visible, currMm.dx, currMm.dy, radiusMm),
    };

    if (connectFromLast && _lastEraserDesignMm != null) {
      final prev = _lastEraserDesignMm!;
      final delta = currMm - prev;
      final dist = delta.distance;
      final step = math.max(0.25, radiusMm * 0.5);
      if (dist > step) {
        final steps = (dist / step).ceil();
        for (var i = 1; i < steps; i++) {
          final t = i / steps;
          final p = prev + delta * t;
          touched.addAll(
            findObjectsTouchedByBrush(visible, p.dx, p.dy, radiusMm),
          );
        }
      }
    }

    _lastEraserDesignMm = currMm;
    if (touched.isNotEmpty) {
      widget.controller.excludeObjects(touched);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final c = widget.controller;

    return ListenableBuilder(
      listenable: Listenable.merge([c, widget.canvasController]),
      builder: (context, _) {
        _ensureStitchImageCache();
        final bg = c.lightFabric
            ? const Color(0xFFF2F2EE)
            : const Color(0xFF0E1318);
        final rulerBg = c.lightFabric
            ? const Color(0xFFE7E7E1)
            : const Color(0xFF141C24);
        final rulerFg = c.lightFabric
            ? const Color(0xFF475569)
            : const Color(0xFF94A3B8);

        return Container(
          color: bg,
          child: LayoutBuilder(
            builder: (context, outerConstraints) {
              final showRulers = c.showRulers;
              final topRulerH = showRulers ? _topRulerHeight : 0.0;
              final leftRulerW = showRulers ? _leftRulerWidth : 0.0;
              final plotSize = Size(
                math.max(10, outerConstraints.maxWidth - leftRulerW),
                math.max(10, outerConstraints.maxHeight - topRulerH),
              );
              final vp = _computeViewport(plotSize);
              final selectionBox =
                  (_boxStartLocal != null && _boxCurrentLocal != null)
                      ? Rect.fromPoints(_boxStartLocal!, _boxCurrentLocal!)
                      : null;
              final shapePreviewPoints = (c.isVectorShapeTool &&
                      _shapeStartDesignMm != null &&
                      _shapeCurrentDesignMm != null)
                  ? (c.activeTool == StudioTool.drawLine
                      ? [
                          Point2D(
                            x: _shapeStartDesignMm!.dx,
                            y: _shapeStartDesignMm!.dy,
                          ),
                          Point2D(
                            x: _shapeCurrentDesignMm!.dx,
                            y: _shapeCurrentDesignMm!.dy,
                          ),
                        ]
                      : c.activeTool == StudioTool.drawArc
                          ? buildArcPolyline(
                              _shapeStartDesignMm!.dx,
                              _shapeStartDesignMm!.dy,
                              _shapeCurrentDesignMm!.dx,
                              _shapeCurrentDesignMm!.dy,
                              sweepAngleDeg: c.arcSweepDeg,
                              closedPie: c.arcClosedPie,
                            )
                          : c.activeTool == StudioTool.drawSpiral
                              ? buildSpiralPolyline(
                                  _shapeStartDesignMm!.dx,
                                  _shapeStartDesignMm!.dy,
                                  _shapeCurrentDesignMm!.dx,
                                  _shapeCurrentDesignMm!.dy,
                                  turns: c.spiralTurns,
                                )
                              : buildVectorPrimitiveRing(
                          tool: c.activeTool,
                          x0: _shapeStartDesignMm!.dx,
                          y0: _shapeStartDesignMm!.dy,
                          x1: _shapeCurrentDesignMm!.dx,
                          y1: _shapeCurrentDesignMm!.dy,
                          polygonSides: c.polygonSides,
                          starMode: c.polygonStarMode,
                          starInnerRatio: c.starInnerRatio,
                          rectCornerRadiusMm: c.rectCornerRadiusMm,
                        ))
                  : null;
              final shapePreviewBoundsMm = (c.isVectorShapeTool &&
                      _shapeStartDesignMm != null &&
                      _shapeCurrentDesignMm != null)
                  ? Rect.fromPoints(
                      _shapeStartDesignMm!,
                      _shapeCurrentDesignMm!,
                    )
                  : null;
              final shapePreviewLabel = shapePreviewBoundsMm == null
                  ? null
                  : (c.activeTool == StudioTool.drawLine
                      ? '${(_shapeCurrentDesignMm! - _shapeStartDesignMm!).distance.toStringAsFixed(1)} mm'
                      : '${shapePreviewBoundsMm.width.toStringAsFixed(1)} × ${shapePreviewBoundsMm.height.toStringAsFixed(1)} mm');

              return Column(
                children: [
                  // Top Ruler Strip
                  if (showRulers)
                    SizedBox(
                      height: _topRulerHeight,
                      child: Row(
                        children: [
                          Container(
                            width: _leftRulerWidth,
                            height: _topRulerHeight,
                            decoration: BoxDecoration(
                              color: rulerBg,
                              border: Border(
                                right: BorderSide(color: cs.outlineVariant),
                                bottom: BorderSide(color: cs.outlineVariant),
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              'mm',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                                color: rulerFg,
                              ),
                            ),
                          ),
                          Expanded(
                            child: GestureDetector(
                              key: const ValueKey('top_ruler_drag_target'),
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragStart: (d) {
                                final hoopMm = vp.screenToHoopMm(
                                  Offset(d.localPosition.dx, 0),
                                );
                                _dragRulerGuideId = c
                                    .addRulerGuide(
                                      isHorizontal: true,
                                      coordHoopMm: hoopMm.dy,
                                    )
                                    .id;
                              },
                              onVerticalDragUpdate: (d) {
                                if (_dragRulerGuideId == null) return;
                                final hoopMm = vp.screenToHoopMm(
                                  Offset(
                                    d.localPosition.dx,
                                    d.localPosition.dy - _topRulerHeight,
                                  ),
                                );
                                c.moveRulerGuide(
                                  _dragRulerGuideId!,
                                  hoopMm.dy,
                                );
                              },
                              onVerticalDragEnd: (_) {
                                _dragRulerGuideId = null;
                              },
                              child: ValueListenableBuilder<Offset?>(
                                valueListenable:
                                    widget.canvasController.cursorMmNotifier,
                                builder: (context, cursorMm, _) {
                                  return CustomPaint(
                                    size: Size(plotSize.width, _topRulerHeight),
                                    painter: _RulerPainter(
                                      horizontal: true,
                                      viewport: vp,
                                      cursorMm: cursorMm,
                                      bgColor: rulerBg,
                                      fgColor: rulerFg,
                                      borderColor: cs.outlineVariant,
                                      accentColor: cs.primary,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Left Ruler + Infinite Hoop Plot Area
                  Expanded(
                    child: Row(
                      children: [
                        if (showRulers)
                          SizedBox(
                            width: _leftRulerWidth,
                            child: GestureDetector(
                              key: const ValueKey('left_ruler_drag_target'),
                              behavior: HitTestBehavior.opaque,
                              onHorizontalDragStart: (d) {
                                final hoopMm = vp.screenToHoopMm(
                                  Offset(0, d.localPosition.dy),
                                );
                                _dragRulerGuideId = c
                                    .addRulerGuide(
                                      isHorizontal: false,
                                      coordHoopMm: hoopMm.dx,
                                    )
                                    .id;
                              },
                              onHorizontalDragUpdate: (d) {
                                if (_dragRulerGuideId == null) return;
                                final hoopMm = vp.screenToHoopMm(
                                  Offset(
                                    d.localPosition.dx - _leftRulerWidth,
                                    d.localPosition.dy,
                                  ),
                                );
                                c.moveRulerGuide(
                                  _dragRulerGuideId!,
                                  hoopMm.dx,
                                );
                              },
                              onHorizontalDragEnd: (_) {
                                _dragRulerGuideId = null;
                              },
                              child: ValueListenableBuilder<Offset?>(
                                valueListenable:
                                    widget.canvasController.cursorMmNotifier,
                                builder: (context, cursorMm, _) {
                                  return CustomPaint(
                                    size: Size(_leftRulerWidth, plotSize.height),
                                    painter: _RulerPainter(
                                      horizontal: false,
                                      viewport: vp,
                                      cursorMm: cursorMm,
                                      bgColor: rulerBg,
                                      fgColor: rulerFg,
                                      borderColor: cs.outlineVariant,
                                      accentColor: cs.primary,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        Expanded(
                          child: ClipRect(
                            child: MouseRegion(
                              cursor: _cursorForTool(c.activeTool),
                              onHover: (e) {
                                widget.canvasController.setCursorMm(
                                  vp.screenToHoopMm(e.localPosition),
                                );
                                if (c.activeTool == StudioTool.eraser) {
                                  setState(
                                    () => _eraserHoverLocal = e.localPosition,
                                  );
                                } else if (c.activeTool ==
                                    StudioTool.pathEraser) {
                                  setState(
                                    () =>
                                        _pathEraserHoverLocal = e.localPosition,
                                  );
                                } else if (c.isBezierTool) {
                                  final rawHover =
                                      vp.screenToDesignMm(e.localPosition);
                                  var nearClose = false;
                                  if (c.canCloseBezier &&
                                      c.bezierDraftAnchors.isNotEmpty) {
                                    final first =
                                        c.bezierDraftAnchors.first.position;
                                    final firstPx =
                                        vp.designMmToScreen(first.x, first.y);
                                    nearClose = (e.localPosition - firstPx)
                                            .distance <=
                                        11.0;
                                  }
                                  final snap = nearClose
                                      ? null
                                      : _snapDesignOffset(rawHover, vp);
                                  setState(() {
                                    _drawHoverDesignMm = snap == null
                                        ? rawHover
                                        : Offset(snap.point.x, snap.point.y);
                                    _activeSnapIndicatorDesignMm =
                                        snap != null && snap.didSnap
                                            ? snap.point
                                            : null;
                                    _isHoveringBezierClose = nearClose;
                                  });
                                } else if (c.isDrawingTool) {
                                  final rawHover =
                                      vp.screenToDesignMm(e.localPosition);
                                  final snap = _snapDesignOffset(rawHover, vp);
                                  setState(() {
                                    _drawHoverDesignMm =
                                        Offset(snap.point.x, snap.point.y);
                                    _activeSnapIndicatorDesignMm =
                                        snap.didSnap ? snap.point : null;
                                  });
                                } else if (c.activeTool ==
                                        StudioTool.nodeEdit &&
                                    !_isDraggingNode) {
                                  final hovered = _hitTestSelectedNode(
                                    e.localPosition,
                                    vp,
                                  );
                                  final nextSeg = hovered == null
                                      ? _hitTestSelectedSegment(
                                          e.localPosition,
                                          vp,
                                        )
                                      : null;
                                  if (hovered != _hoveredNodeHandle ||
                                      nextSeg != _hoveredSegmentTarget) {
                                    setState(() {
                                      _hoveredNodeHandle = hovered;
                                      _hoveredSegmentTarget = nextSeg;
                                    });
                                  }
                                }
                              },
                              onExit: (_) {
                                widget.canvasController.setCursorMm(null);
                                if (_eraserHoverLocal != null ||
                                    _pathEraserHoverLocal != null ||
                                    _drawHoverDesignMm != null ||
                                    _isHoveringBezierClose ||
                                    _hoveredNodeHandle != null ||
                                    _hoveredSegmentTarget != null) {
                                  setState(() {
                                    _eraserHoverLocal = null;
                                    _pathEraserHoverLocal = null;
                                    _drawHoverDesignMm = null;
                                    _isHoveringBezierClose = false;
                                    _hoveredNodeHandle = null;
                                    _hoveredSegmentTarget = null;
                                  });
                                }
                              },
                              child: Listener(
                                onPointerSignal: (signal) {
                                  if (signal is PointerScrollEvent) {
                                    final factor =
                                        signal.scrollDelta.dy < 0 ? 1.15 : 1 / 1.15;
                                    widget.canvasController.zoomBy(
                                      factor,
                                      anchorPx: signal.localPosition,
                                      viewportSize: plotSize,
                                    );
                                  }
                                },
                                onPointerDown: (e) =>
                                    _handlePointerDown(e, plotSize),
                                onPointerMove: (e) =>
                                    _handlePointerMove(e, plotSize),
                                onPointerUp: (e) =>
                                    _handlePointerUp(e, plotSize),
                                onPointerCancel: _handlePointerCancel,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    RepaintBoundary(
                                      child: CustomPaint(
                                        painter: _StudioCanvasPainter(
                                          viewport: vp,
                                          cachedStitchImage: _cachedStitchImage,
                                          cachedImageBoundsMm:
                                              _cachedImageBoundsMm,
                                          visibleObjects:
                                              c.visibleTransformedObjects,
                                          itemsById: {
                                            for (final it in c.activeItems)
                                              it.id: it,
                                          },
                                          selectedIds: c.selectedObjectIds,
                                          hoopLabel: s.hoopDimensionsLabel(
                                            c.machinePreset.hoopWidthMm.toInt(),
                                            c.machinePreset.hoopHeightMm.toInt(),
                                          ),
                                          hoopOverflow: c.exceedsHoop,
                                          lightFabric: c.lightFabric,
                                          showGrid: c.showGrid,
                                          gridSpacingMm: c.gridSpacingMm,
                                          smartGuides: _activeSmartGuides,
                                          snapIndicatorDesignMm:
                                              _activeSnapIndicatorDesignMm,
                                          showHoop: c.showHoop,
                                          isVectorMode: c.workspaceMode ==
                                              StudioWorkspaceMode.vector,
                                          showVectors: c.showVectors ||
                                              c.workspaceMode ==
                                                  StudioWorkspaceMode.vector,
                                          showNodes:
                                              c.activeTool == StudioTool.nodeEdit,
                                          selectedNodeHandle:
                                              c.selectedNodeHandle,
                                          activeNodeHandle:
                                              _activeNodeHandle ??
                                              _hoveredNodeHandle,
                                          hoveredSegmentTarget:
                                              c.activeTool ==
                                                      StudioTool.nodeEdit
                                                  ? _hoveredSegmentTarget
                                                  : null,
                                          selectionBox: selectionBox,
                                          eraserCenter:
                                              c.activeTool == StudioTool.eraser
                                                  ? _eraserHoverLocal
                                                  : null,
                                          eraserRadiusPx: _eraserScreenRadiusPx,
                                          knifeStartDesignMm:
                                              _knifeStartDesignMm,
                                          knifeCurrentDesignMm:
                                              _knifeCurrentDesignMm,
                                          pencilStrokeDesignMm:
                                              _pencilStrokeDesignMm,
                                          pencilNearClose: _pencilNearClose,
                                          pathEraserStrokeDesignMm:
                                              _pathEraserStrokeDesignMm,
                                          pathEraserHoverLocal:
                                              c.activeTool ==
                                                      StudioTool.pathEraser
                                                  ? _pathEraserHoverLocal
                                                  : null,
                                          pathEraserRadiusMm:
                                              c.pathEraserRadiusMm,
                                          activeDrawTool: c.isDrawingTool
                                              ? c.activeTool
                                              : null,
                                          draftPoints: c.draftPoints,
                                          bezierDraftAnchors:
                                              c.bezierDraftAnchors,
                                          hoveringBezierClose:
                                              _isHoveringBezierClose,
                                          selectedBezierPaths: {
                                            for (final id in c.selectedObjectIds)
                                              if (c.transformedBezierPathFor(
                                                      id) !=
                                                  null)
                                                id: c.transformedBezierPathFor(
                                                    id)!,
                                          },
                                          drawHoverDesignMm: _drawHoverDesignMm,
                                          drawColor: Color(
                                            c.activeDrawColor.argb,
                                          ),
                                          drawSatinWidthMm:
                                              defaultStitchParams().satinWidthMm,
                                          shapePreviewPoints:
                                              shapePreviewPoints,
                                          shapePreviewBoundsMm:
                                              shapePreviewBoundsMm,
                                          shapePreviewLabel: shapePreviewLabel,
                                          simulatorVisible: c.simulatorVisible,
                                          simulatorTimeline:
                                              c.simulatorTimeline,
                                          simulatorStitchNotifier:
                                              c.simulatorStitchNotifier,
                                          trueView: c.trueView,
                                          showJumps: c.showJumps,
                                          showNeedleDrops: c.showNeedleDrops,
                                          angleGizmo: _activeAngleGizmo(vp),
                                          draggingAngleGizmo:
                                              _isDraggingAngleGizmo,
                                          selectionHandles:
                                              _activeSelectionHandles(vp),
                                          activeSelectionHandle:
                                              _activeSelectionHandle,
                                          selectionHandlePreviewLabel:
                                              _handlePreviewLabel,
                                          wireframeMode: c.wireframeMode,
                                          isInIsolationMode:
                                              c.isInIsolationMode,
                                          isolatedIds: c.isInIsolationMode
                                              ? c.activeItems
                                                  .where(c.isItemInIsolation)
                                                  .map((i) => i.id)
                                                  .toSet()
                                              : const <String>{},
                                          artboards: c.artboards,
                                          activeArtboardId: c.activeArtboardId,
                                          rulerGuides: c.guides,
                                        ),
                                      ),
                                    ),

                                    // Empty state card over the visible hoop
                                    if (c.activeItems.isEmpty &&
                                        !c.isBusy &&
                                        !c.isDrawingTool &&
                                        !c.isBezierTool &&
                                        !c.isVectorShapeTool &&
                                        c.activeTool != StudioTool.drawText)
                                      Center(
                                        child: Card(
                                          elevation: 2,
                                          color: cs.surface.withValues(
                                            alpha: 0.92,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            side: BorderSide(
                                              color: cs.outlineVariant,
                                            ),
                                          ),
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 340,
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.all(20),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.crop_free_rounded,
                                                    size: 36,
                                                    color: cs.primary,
                                                  ),
                                                  const SizedBox(height: 10),
                                                  Text(
                                                    s.canvasEmptyTitle,
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontSize: 15,
                                                      fontWeight: FontWeight.w700,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    s.canvasEmptySubtitle,
                                                    textAlign: TextAlign.center,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 14),
                                                  Wrap(
                                                    spacing: 8,
                                                    runSpacing: 8,
                                                    alignment:
                                                        WrapAlignment.center,
                                                    children: [
                                                      FilledButton.icon(
                                                        onPressed:
                                                            widget.onImportFile,
                                                        icon: const Icon(
                                                          Icons.file_open_outlined,
                                                          size: 16,
                                                        ),
                                                        label: Text(
                                                          s.importPngSvg,
                                                        ),
                                                      ),
                                                      OutlinedButton.icon(
                                                        onPressed:
                                                            widget.onLoadSample,
                                                        icon: const Icon(
                                                          Icons.stars_outlined,
                                                          size: 16,
                                                        ),
                                                        label: Text(
                                                          s.trySampleEmblem,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Text / Lettering tool HUD (T)
                                    if (c.activeTool == StudioTool.drawText)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Listener(
                                            onPointerDown: (_) =>
                                                _suppressNextCanvasPointerDown =
                                                    true,
                                            child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.surface.withValues(
                                                alpha: 0.94,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: cs.primary,
                                              ),
                                            ),
                                            child: Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Icon(
                                                  Icons.text_fields_rounded,
                                                  size: 15,
                                                  color: cs.primary,
                                                ),
                                                Text(
                                                  s.textToolHudHint,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: cs.onSurface,
                                                  ),
                                                ),
                                                FilledButton.tonalIcon(
                                                  key: const ValueKey(
                                                    'canvas_insert_text_btn',
                                                  ),
                                                  onPressed: () =>
                                                      _openTextComposerDialog(
                                                    const Point2D(x: 0, y: 0),
                                                  ),
                                                  icon: const Icon(
                                                    Icons.add_rounded,
                                                    size: 14,
                                                  ),
                                                  label: Text(
                                                    s.insertTextButton,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                    ),
                                                  ),
                                                  style: FilledButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    minimumSize:
                                                        const Size(0, 24),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      ),

                                    // Eyedropper tool HUD (I)
                                    if (c.activeTool == StudioTool.eyedropper)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Listener(
                                            onPointerDown: (_) =>
                                                _suppressNextCanvasPointerDown =
                                                    true,
                                            child: Container(
                                              key: const ValueKey(
                                                'eyedropper_hud',
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: cs.surface.withValues(
                                                  alpha: 0.94,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: cs.primary,
                                                ),
                                              ),
                                              child: Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.colorize_rounded,
                                                    size: 15,
                                                    color: cs.primary,
                                                  ),
                                                  Container(
                                                    width: 14,
                                                    height: 14,
                                                    decoration: BoxDecoration(
                                                      color: Color(
                                                        c.sampledStyle?.swatch
                                                                .argb ??
                                                            c.activeDrawColor
                                                                .argb,
                                                      ),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: cs.outline,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    s.eyedropperHudHint,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Knife / Scissors tool HUD (K)
                                    if (c.activeTool == StudioTool.knife)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Listener(
                                            onPointerDown: (_) =>
                                                _suppressNextCanvasPointerDown =
                                                    true,
                                            child: Container(
                                              key: const ValueKey('knife_hud'),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: cs.surface.withValues(
                                                  alpha: 0.94,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: cs.primary,
                                                ),
                                              ),
                                              child: Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons.content_cut_rounded,
                                                    size: 15,
                                                    color: cs.primary,
                                                  ),
                                                  Text(
                                                    s.knifeHudHint,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Pencil / Freehand tool HUD (D)
                                    if (c.activeTool == StudioTool.drawPencil)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Listener(
                                            onPointerDown: (_) =>
                                                _suppressNextCanvasPointerDown =
                                                    true,
                                            child: Container(
                                              key: const ValueKey('pencil_hud'),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: cs.surface.withValues(
                                                  alpha: 0.94,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: cs.primary,
                                                ),
                                              ),
                                              child: Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Container(
                                                    width: 12,
                                                    height: 12,
                                                    decoration: BoxDecoration(
                                                      color: Color(
                                                        c.activeDrawColor.argb,
                                                      ),
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: cs.outline,
                                                      ),
                                                    ),
                                                  ),
                                                  Text(
                                                    s.pencilHudHint,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${s.pencilSmoothLabel}:',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                  for (final tol in const [
                                                    0.15,
                                                    0.35,
                                                    0.70,
                                                  ])
                                                    ChoiceChip(
                                                      showCheckmark: false,
                                                      label: Text(
                                                        '${tol.toStringAsFixed(2)} mm',
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                        ),
                                                      ),
                                                      selected:
                                                          (c.pencilSmoothMm -
                                                                      tol)
                                                                  .abs() <
                                                              0.05,
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      materialTapTargetSize:
                                                          MaterialTapTargetSize
                                                              .shrinkWrap,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 4,
                                                      ),
                                                      onSelected: (_) => c
                                                          .setPencilSmoothMm(
                                                        tol,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Path Eraser tool HUD (X)
                                    if (c.activeTool == StudioTool.pathEraser)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Listener(
                                            onPointerDown: (_) =>
                                                _suppressNextCanvasPointerDown =
                                                    true,
                                            child: Container(
                                              key: const ValueKey(
                                                'path_eraser_hud',
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: cs.surface.withValues(
                                                  alpha: 0.94,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                                border: Border.all(
                                                  color: cs.primary,
                                                ),
                                              ),
                                              child: Wrap(
                                                spacing: 8,
                                                runSpacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  Icon(
                                                    Icons
                                                        .cleaning_services_outlined,
                                                    size: 15,
                                                    color: cs.primary,
                                                  ),
                                                  Text(
                                                    s.pathEraserHudHint,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w500,
                                                      color: cs.onSurface,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${s.pathEraserRadiusLabel}:',
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                  for (final rad in const [
                                                    1.0,
                                                    2.0,
                                                    4.0,
                                                  ])
                                                    ChoiceChip(
                                                      showCheckmark: false,
                                                      label: Text(
                                                        '${rad.toStringAsFixed(0)} mm',
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                        ),
                                                      ),
                                                      selected:
                                                          (c.pathEraserRadiusMm -
                                                                      rad)
                                                                  .abs() <
                                                              0.2,
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      materialTapTargetSize:
                                                          MaterialTapTargetSize
                                                              .shrinkWrap,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 4,
                                                      ),
                                                      onSelected: (_) => c
                                                          .setPathEraserRadiusMm(
                                                        rad,
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Vector shape primitive HUD (U / O / P)
                                    if (c.isVectorShapeTool)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.surface.withValues(
                                                alpha: 0.94,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: cs.primary,
                                              ),
                                            ),
                                            child: Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Tooltip(
                                                  message: s.applyColorTooltip,
                                                  child: InkWell(
                                                    onTap: () async {
                                                      final chosen =
                                                          await showBrotherColorPickerDialog(
                                                        context,
                                                        currentIndex: c
                                                            .activeDrawColor
                                                            .index,
                                                      );
                                                      if (chosen != null) {
                                                        c.setCustomDrawColor(
                                                          chosen,
                                                        );
                                                      }
                                                    },
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      10,
                                                    ),
                                                    child: Container(
                                                      width: 16,
                                                      height: 16,
                                                      decoration: BoxDecoration(
                                                        color: Color(
                                                          c.activeDrawColor
                                                              .argb,
                                                        ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: cs.outline,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  switch (c.activeTool) {
                                                    StudioTool.drawRect =>
                                                      s.shapeHintRect,
                                                    StudioTool.drawEllipse =>
                                                      s.shapeHintEllipse,
                                                    StudioTool.drawPolygon =>
                                                      c.polygonStarMode
                                                          ? s.shapeHintStar
                                                          : s.shapeHintPolygon,
                                                    StudioTool.drawLine =>
                                                      s.shapeHintLine,
                                                    StudioTool.drawArc =>
                                                      '${s.toolArc} (${c.arcSweepDeg.round()}°)',
                                                    StudioTool.drawSpiral =>
                                                      '${s.toolSpiral} (${c.spiralTurns.toStringAsFixed(1)}t)',
                                                    _ => s.shapeHintRect,
                                                  },
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: cs.onSurface,
                                                  ),
                                                ),
                                                if (c.activeTool ==
                                                    StudioTool.drawRect)
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        '${s.rectCornerRadiusLabel}:',
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          color: cs
                                                              .onSurfaceVariant,
                                                        ),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(
                                                          Icons.remove_rounded,
                                                          size: 14,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                          minWidth: 22,
                                                          minHeight: 22,
                                                        ),
                                                        onPressed: c
                                                                    .rectCornerRadiusMm >
                                                                0.05
                                                            ? () => c
                                                                .setRectCornerRadiusMm(
                                                                  c.rectCornerRadiusMm -
                                                                      1.0,
                                                                )
                                                            : null,
                                                      ),
                                                      Text(
                                                        '${c.rectCornerRadiusMm.toStringAsFixed(0)} mm',
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                      IconButton(
                                                        icon: const Icon(
                                                          Icons.add_rounded,
                                                          size: 14,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                          minWidth: 22,
                                                          minHeight: 22,
                                                        ),
                                                        onPressed: c
                                                                    .rectCornerRadiusMm <
                                                                20.0
                                                            ? () => c
                                                                .setRectCornerRadiusMm(
                                                                  c.rectCornerRadiusMm +
                                                                      1.0,
                                                                )
                                                            : null,
                                                      ),
                                                    ],
                                                  ),
                                                if (c.activeTool ==
                                                    StudioTool.drawPolygon) ...[
                                                  ChoiceChip(
                                                    key: const ValueKey(
                                                      'shape_mode_polygon',
                                                    ),
                                                    showCheckmark: false,
                                                    label: Text(
                                                      s.shapeModePolygon,
                                                      style: const TextStyle(
                                                        fontSize: 10.5,
                                                      ),
                                                    ),
                                                    selected:
                                                        !c.polygonStarMode,
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    materialTapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 4,
                                                    ),
                                                    onSelected: (v) {
                                                      if (v) {
                                                        c.setPolygonStarMode(
                                                          false,
                                                        );
                                                      }
                                                    },
                                                  ),
                                                  ChoiceChip(
                                                    key: const ValueKey(
                                                      'shape_mode_star',
                                                    ),
                                                    showCheckmark: false,
                                                    label: Text(
                                                      s.shapeModeStar,
                                                      style: const TextStyle(
                                                        fontSize: 10.5,
                                                      ),
                                                    ),
                                                    selected: c.polygonStarMode,
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    materialTapTargetSize:
                                                        MaterialTapTargetSize
                                                            .shrinkWrap,
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 4,
                                                    ),
                                                    onSelected: (v) {
                                                      if (v) {
                                                        c.setPolygonStarMode(
                                                          true,
                                                        );
                                                      }
                                                    },
                                                  ),
                                                  Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        '${s.shapeSidesLabel}:',
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          color: cs
                                                              .onSurfaceVariant,
                                                        ),
                                                      ),
                                                      IconButton(
                                                        tooltip: s.decreaseSidesTooltip,
                                                        icon: const Icon(
                                                          Icons.remove_rounded,
                                                          size: 14,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                          minWidth: 22,
                                                          minHeight: 22,
                                                        ),
                                                        onPressed: c
                                                                    .polygonSides >
                                                                3
                                                            ? () =>
                                                                c.setPolygonSides(
                                                                  c.polygonSides -
                                                                      1,
                                                                )
                                                            : null,
                                                      ),
                                                      Text(
                                                        '${c.polygonSides}',
                                                        style: const TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                      ),
                                                      IconButton(
                                                        tooltip: s.increaseSidesTooltip,
                                                        icon: const Icon(
                                                          Icons.add_rounded,
                                                          size: 14,
                                                        ),
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        padding:
                                                            EdgeInsets.zero,
                                                        constraints:
                                                            const BoxConstraints(
                                                          minWidth: 22,
                                                          minHeight: 22,
                                                        ),
                                                        onPressed: c
                                                                    .polygonSides <
                                                                12
                                                            ? () =>
                                                                c.setPolygonSides(
                                                                  c.polygonSides +
                                                                      1,
                                                                )
                                                            : null,
                                                      ),
                                                    ],
                                                  ),
                                                  if (c.polygonStarMode)
                                                    Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Text(
                                                          '${s.shapeInnerRatioLabel}:',
                                                          style: TextStyle(
                                                            fontSize: 10.5,
                                                            color: cs
                                                                .onSurfaceVariant,
                                                          ),
                                                        ),
                                                        IconButton(
                                                          tooltip: s.decreaseInnerRatioTooltip,
                                                          icon: const Icon(
                                                            Icons
                                                                .remove_rounded,
                                                            size: 14,
                                                          ),
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          padding:
                                                              EdgeInsets.zero,
                                                          constraints:
                                                              const BoxConstraints(
                                                            minWidth: 22,
                                                            minHeight: 22,
                                                          ),
                                                          onPressed: c
                                                                      .starInnerRatio >
                                                                  0.25
                                                              ? () =>
                                                                  c.setStarInnerRatio(
                                                                    c.starInnerRatio -
                                                                        0.05,
                                                                  )
                                                              : null,
                                                        ),
                                                        Text(
                                                          '${(c.starInnerRatio * 100).round()}%',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 10.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                        IconButton(
                                                          tooltip: s.increaseInnerRatioTooltip,
                                                          icon: const Icon(
                                                            Icons.add_rounded,
                                                            size: 14,
                                                          ),
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          padding:
                                                              EdgeInsets.zero,
                                                          constraints:
                                                              const BoxConstraints(
                                                            minWidth: 22,
                                                            minHeight: 22,
                                                          ),
                                                          onPressed: c
                                                                      .starInnerRatio <
                                                                  0.80
                                                              ? () =>
                                                                  c.setStarInnerRatio(
                                                                    c.starInnerRatio +
                                                                        0.05,
                                                                  )
                                                              : null,
                                                        ),
                                                      ],
                                                    ),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Pen / Bézier curve HUD badge (B)
                                    if (c.isBezierTool)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.surface.withValues(
                                                alpha: 0.94,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: cs.primary,
                                              ),
                                            ),
                                            child: Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Tooltip(
                                                  message: s.applyColorTooltip,
                                                  child: InkWell(
                                                    onTap: () async {
                                                      final chosen =
                                                          await showBrotherColorPickerDialog(
                                                        context,
                                                        currentIndex: c
                                                            .activeDrawColor
                                                            .index,
                                                      );
                                                      if (chosen != null) {
                                                        c.setCustomDrawColor(
                                                          chosen,
                                                        );
                                                      }
                                                    },
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      10,
                                                    ),
                                                    child: Container(
                                                      width: 14,
                                                      height: 14,
                                                      decoration: BoxDecoration(
                                                        color: Color(
                                                          c.activeDrawColor
                                                              .argb,
                                                        ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: cs.outline,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  s.bezierDraftHint(
                                                    c.bezierDraftAnchors.length,
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: cs.onSurface,
                                                  ),
                                                ),
                                                FilledButton.tonal(
                                                  onPressed: c.canCloseBezier
                                                      ? () =>
                                                          c.commitBezierDraft(
                                                            closed: true,
                                                          )
                                                      : null,
                                                  style: FilledButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    minimumSize:
                                                        const Size(0, 24),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    s.bezierCloseFill,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                    ),
                                                  ),
                                                ),
                                                OutlinedButton(
                                                  onPressed:
                                                      c.canFinishBezierOpen
                                                          ? () => c
                                                              .commitBezierDraft(
                                                                closed: false,
                                                              )
                                                          : null,
                                                  style:
                                                      OutlinedButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    minimumSize:
                                                        const Size(0, 24),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 8,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    s.bezierFinishOpen,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                    ),
                                                  ),
                                                ),
                                                TextButton(
                                                  onPressed: c.isBezierDraft
                                                      ? c.cancelBezierDraft
                                                      : null,
                                                  style: TextButton.styleFrom(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    minimumSize:
                                                        const Size(0, 24),
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    s.cancelDrawing,
                                                    style: const TextStyle(
                                                      fontSize: 10.5,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Manual drawing HUD badge (R / S / F)
                                    if (c.isDrawingTool)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.surface.withValues(
                                                alpha: 0.94,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: cs.primary,
                                              ),
                                            ),
                                            child: Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    Container(
                                                      width: 10,
                                                      height: 10,
                                                      decoration: BoxDecoration(
                                                        color: Color(
                                                          c.activeDrawColor
                                                              .argb,
                                                        ),
                                                        shape: BoxShape.circle,
                                                        border: Border.all(
                                                          color: cs.outline,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 7),
                                                    Flexible(
                                                      child: Text(
                                                        s.drawingHint(
                                                          c.draftPoints.length,
                                                          c.minPointsForActiveDrawTool,
                                                        ),
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight:
                                                              FontWeight.w500,
                                                          color: cs.onSurface,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    FilledButton.tonal(
                                                      onPressed: c.canFinishDraft
                                                          ? () =>
                                                              c.commitDraft()
                                                          : null,
                                                      style: FilledButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        minimumSize:
                                                            const Size(0, 24),
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        s.finishDrawing,
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 4),
                                                    TextButton(
                                                      onPressed: c.isDrawingDraft
                                                          ? c.cancelDraft
                                                          : null,
                                                      style:
                                                          TextButton.styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        minimumSize:
                                                            const Size(0, 24),
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 6,
                                                        ),
                                                      ),
                                                      child: Text(
                                                        s.cancelDrawing,
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Node-edit hint badge (+ delete node action)
                                    if (c.activeTool == StudioTool.nodeEdit &&
                                        c.activeItems.isNotEmpty)
                                      Positioned(
                                        top: 10,
                                        left: 10,
                                        right: 10,
                                        child: Align(
                                          alignment: Alignment.topLeft,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cs.surface.withValues(
                                                alpha: 0.94,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: cs.primary,
                                              ),
                                            ),
                                            child: Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  s.nodeEditHint,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w500,
                                                    color: cs.onSurface,
                                                  ),
                                                ),
                                                if (c.selectedBezierNodeMode !=
                                                    null) ...[
                                                  for (final mode in const [
                                                    BezierNodeMode.corner,
                                                    BezierNodeMode.smooth,
                                                    BezierNodeMode.symmetric,
                                                  ])
                                                    ChoiceChip(
                                                      key: ValueKey(
                                                        'bezier_mode_${mode.name}',
                                                      ),
                                                      showCheckmark: false,
                                                      label: Text(
                                                        switch (mode) {
                                                          BezierNodeMode.corner =>
                                                            s.bezierNodeCorner,
                                                          BezierNodeMode.smooth =>
                                                            s.bezierNodeSmooth,
                                                          BezierNodeMode.symmetric =>
                                                            s.bezierNodeSymmetric,
                                                        },
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                        ),
                                                      ),
                                                      selected: c
                                                              .selectedBezierNodeMode ==
                                                          mode,
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      materialTapTargetSize:
                                                          MaterialTapTargetSize
                                                              .shrinkWrap,
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 4,
                                                      ),
                                                      onSelected: (_) => c
                                                          .setSelectedBezierNodeMode(
                                                        mode,
                                                      ),
                                                    ),
                                                ],
                                                if (c.selectedNodeHandle !=
                                                    null)
                                                  Tooltip(
                                                    message:
                                                        c.canDeleteNodeVertex(
                                                      c.selectedNodeHandle!,
                                                    )
                                                            ? s.deleteNodeMenuItem
                                                            : s.deleteNodeMinVerticesTooltip,
                                                    child: FilledButton
                                                        .tonalIcon(
                                                      onPressed:
                                                          c.canDeleteNodeVertex(
                                                        c.selectedNodeHandle!,
                                                      )
                                                              ? c.deleteSelectedNodeVertex
                                                              : null,
                                                      icon: const Icon(
                                                        Icons
                                                            .delete_outline_rounded,
                                                        size: 14,
                                                      ),
                                                      label: Text(
                                                        s.deleteNode,
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                        ),
                                                      ),
                                                      style: FilledButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        minimumSize:
                                                            const Size(0, 24),
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                if (c.selectedNodeHandle !=
                                                    null)
                                                  Listener(
                                                    onPointerDown: (_) =>
                                                        _suppressNextCanvasPointerDown =
                                                            true,
                                                    child: FilledButton.tonalIcon(
                                                      key: const ValueKey(
                                                        'node_edit_break_btn',
                                                      ),
                                                      onPressed: c
                                                              .canBreakSelectedNode()
                                                          ? c.breakPathAtSelectedNode
                                                          : null,
                                                      icon: const Icon(
                                                        Icons.call_split_rounded,
                                                        size: 14,
                                                      ),
                                                      label: Text(
                                                        s.nodeBreakAction,
                                                        style: const TextStyle(
                                                          fontSize: 10.5,
                                                        ),
                                                      ),
                                                      style: FilledButton
                                                          .styleFrom(
                                                        visualDensity:
                                                            VisualDensity
                                                                .compact,
                                                        minimumSize:
                                                            const Size(0, 24),
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                if (c.canJoinNodes)
                                                  Listener(
                                                    onPointerDown: (_) =>
                                                        _suppressNextCanvasPointerDown =
                                                            true,
                                                    child: Tooltip(
                                                      message: s.nodeJoinTooltip,
                                                      child: FilledButton
                                                          .tonalIcon(
                                                        key: const ValueKey(
                                                          'node_edit_join_btn',
                                                        ),
                                                        onPressed: c
                                                            .joinSelectedPathsOrEndpoints,
                                                        icon: const Icon(
                                                          Icons
                                                              .call_merge_rounded,
                                                          size: 14,
                                                        ),
                                                        label: Text(
                                                          s.nodeJoinAction,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 10.5,
                                                          ),
                                                        ),
                                                        style: FilledButton
                                                            .styleFrom(
                                                          visualDensity:
                                                              VisualDensity
                                                                  .compact,
                                                          minimumSize:
                                                              const Size(0, 24),
                                                          padding:
                                                              const EdgeInsets
                                                                  .symmetric(
                                                            horizontal: 8,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Wireframe mode badge (Ctrl+Y)
                                    if (c.wireframeMode)
                                      Positioned(
                                        left: 12,
                                        top: 12,
                                        child: Container(
                                          key: const ValueKey(
                                            'wireframe_mode_badge',
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cs.secondaryContainer,
                                            borderRadius:
                                                BorderRadius.circular(6),
                                            border: Border.all(
                                              color: cs.secondary,
                                            ),
                                          ),
                                          child: Text(
                                            s.wireframeBadge,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
                                              color: cs.onSecondaryContainer,
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Isolation Mode breadcrumb pill
                                    if (c.isInIsolationMode)
                                      Positioned(
                                        top: 10,
                                        left: c.wireframeMode ? 140 : 12,
                                        child: Material(
                                          elevation: 3,
                                          color: cs.primaryContainer,
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.filter_center_focus_rounded,
                                                  size: 14,
                                                  color: cs.onPrimaryContainer,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  s.isolationBreadcrumb(
                                                    c.isolationLabel ?? '',
                                                  ),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: cs.onPrimaryContainer,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                InkWell(
                                                  key: const ValueKey(
                                                    'canvas_exit_isolation_btn',
                                                  ),
                                                  onTap: c.exitIsolationMode,
                                                  child: Text(
                                                    s.isolationExitButton,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight: FontWeight.w700,
                                                      color: cs.primary,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),

                                    // Floating Navigator Minimap overlay
                                    if (c.showNavigatorMinimap)
                                      Positioned(
                                        right: 12,
                                        bottom: 58,
                                        child: _NavigatorMinimapCard(
                                          controller: c,
                                          canvasController:
                                              widget.canvasController,
                                          viewport: vp,
                                          plotSize: plotSize,
                                          onClose: () =>
                                              c.setNavigatorMinimap(false),
                                        ),
                                      ),

                                    // Floating Restore Deleted chip
                                    if (c.excludedCount > 0)
                                      Positioned(
                                        left: 12,
                                        bottom: 12,
                                        child: Tooltip(
                                          message: s.restoreDeletedTooltip,
                                          child: ActionChip(
                                            avatar: Icon(
                                              Icons.restore_rounded,
                                              size: 16,
                                              color: cs.onPrimaryContainer,
                                            ),
                                            label: Text(
                                              '${s.restoreDeleted} (${c.excludedCount})',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: cs.onPrimaryContainer,
                                              ),
                                            ),
                                            backgroundColor:
                                                cs.primaryContainer,
                                            side: BorderSide(color: cs.primary),
                                            onPressed: c.restoreAllExcluded,
                                          ),
                                        ),
                                      ),

                                    // Floating bottom-right zoom pill
                                    Positioned(
                                      right: 12,
                                      bottom: 12,
                                      child: Material(
                                        elevation: 2,
                                        color: cs.surface.withValues(alpha: 0.94),
                                        borderRadius: BorderRadius.circular(8),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 4,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(8),
                                            border: Border.all(
                                              color: cs.outlineVariant,
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                tooltip: s.zoomOut,
                                                onPressed: widget
                                                    .canvasController.zoomOut,
                                                icon: const Icon(
                                                  Icons.remove_rounded,
                                                  size: 16,
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                              Tooltip(
                                                message: s.zoomResetTooltip,
                                                child: InkWell(
                                                  onTap: widget
                                                      .canvasController.fitHoop,
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 6,
                                                      vertical: 4,
                                                    ),
                                                    child: Text(
                                                      '${(widget.canvasController.zoom * 100).round()}%',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        color: cs.onSurface,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              IconButton(
                                                tooltip: s.zoomIn,
                                                onPressed: widget
                                                    .canvasController.zoomIn,
                                                icon: const Icon(
                                                  Icons.add_rounded,
                                                  size: 16,
                                                ),
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  _SelectionBoxHandleSet? _activeSelectionHandles(_StudioViewport vp) {
    final c = widget.controller;
    if (c.activeTool != StudioTool.select ||
        !c.hasUnlockedSelection ||
        _isDraggingDesign) {
      return null;
    }
    final b = c.unlockedSelectionBoundsDesignMm();
    if (b == null) return null;
    final tl = vp.designMmToScreen(b.minX, b.minY);
    final br = vp.designMmToScreen(b.maxX, b.maxY);
    final rect = Rect.fromPoints(tl, br);
    final topMid = Offset(rect.center.dx, rect.top);
    final rotateKnob = Offset(rect.center.dx, rect.top - 22.0);
    return _SelectionBoxHandleSet(
      rect: rect,
      nw: rect.topLeft,
      ne: rect.topRight,
      se: rect.bottomRight,
      sw: rect.bottomLeft,
      topMid: topMid,
      rotateKnob: rotateKnob,
      boundsDesignMm: b,
    );
  }

  _SelectionHandleKind? _hitTestSelectionHandle(
    Offset localPos,
    _SelectionBoxHandleSet h,
  ) {
    const r = 10.0;
    if ((localPos - h.rotateKnob).distance <= r) return _SelectionHandleKind.rotate;
    if ((localPos - h.nw).distance <= r) return _SelectionHandleKind.nw;
    if ((localPos - h.ne).distance <= r) return _SelectionHandleKind.ne;
    if ((localPos - h.se).distance <= r) return _SelectionHandleKind.se;
    if ((localPos - h.sw).distance <= r) return _SelectionHandleKind.sw;
    return null;
  }

  MouseCursor _cursorForTool(StudioTool tool) {
    if (_isPanning) return SystemMouseCursors.grabbing;
    return switch (tool) {
      StudioTool.pan => SystemMouseCursors.grab,
      StudioTool.boxSelect => SystemMouseCursors.precise,
      StudioTool.eraser => SystemMouseCursors.none,
      StudioTool.pathEraser => SystemMouseCursors.none,
      StudioTool.drawPencil => SystemMouseCursors.precise,
      StudioTool.nodeEdit =>
        (_isDraggingNode || _hoveredNodeHandle != null)
            ? SystemMouseCursors.move
            : _hoveredSegmentTarget != null
                ? SystemMouseCursors.click
                : SystemMouseCursors.precise,
      StudioTool.drawText => SystemMouseCursors.text,
      StudioTool.eyedropper => SystemMouseCursors.click,
      StudioTool.knife => SystemMouseCursors.precise,
      StudioTool.drawRunning ||
      StudioTool.drawSatin ||
      StudioTool.drawTatami ||
      StudioTool.drawBezier ||
      StudioTool.drawRect ||
      StudioTool.drawEllipse ||
      StudioTool.drawPolygon ||
      StudioTool.drawLine ||
      StudioTool.drawArc ||
      StudioTool.drawSpiral =>
        SystemMouseCursors.precise,
      _ => SystemMouseCursors.basic,
    };
  }
}

class _StudioViewport {
  const _StudioViewport({
    required this.pxPerMm,
    required this.originScreen,
    required this.hoopWidthMm,
    required this.hoopHeightMm,
    required this.designCenterX,
    required this.designCenterY,
    required this.offsetXMm,
    required this.offsetYMm,
  });

  final double pxPerMm;
  final Offset originScreen;
  final double hoopWidthMm;
  final double hoopHeightMm;
  final double designCenterX;
  final double designCenterY;
  final double offsetXMm;
  final double offsetYMm;

  static _StudioViewport compute({
    required Size size,
    required double hoopWidthMm,
    required double hoopHeightMm,
    required double zoom,
    required Offset panPx,
    required double designCenterX,
    required double designCenterY,
    required double offsetXMm,
    required double offsetYMm,
  }) {
    final hw = math.max(10.0, hoopWidthMm);
    final hh = math.max(10.0, hoopHeightMm);
    const pad = 42.0;
    final availW = math.max(10.0, size.width - pad * 2);
    final availH = math.max(10.0, size.height - pad * 2);
    final basePxPerMm = math.min(availW / hw, availH / hh);

    return _StudioViewport(
      pxPerMm: basePxPerMm * zoom,
      originScreen: Offset(size.width * 0.5, size.height * 0.5) + panPx,
      hoopWidthMm: hw,
      hoopHeightMm: hh,
      designCenterX: designCenterX,
      designCenterY: designCenterY,
      offsetXMm: offsetXMm,
      offsetYMm: offsetYMm,
    );
  }

  Offset hoopMmToScreen(double xMm, double yMm) => Offset(
        originScreen.dx + xMm * pxPerMm,
        originScreen.dy + yMm * pxPerMm,
      );

  Offset screenToHoopMm(Offset screenPos) => Offset(
        (screenPos.dx - originScreen.dx) / pxPerMm,
        (screenPos.dy - originScreen.dy) / pxPerMm,
      );

  Offset designMmToScreen(double xMm, double yMm) => Offset(
        originScreen.dx + (xMm - designCenterX + offsetXMm) * pxPerMm,
        originScreen.dy + (yMm - designCenterY + offsetYMm) * pxPerMm,
      );

  Offset screenToDesignMm(Offset screenPos) => Offset(
        (screenPos.dx - originScreen.dx) / pxPerMm - offsetXMm + designCenterX,
        (screenPos.dy - originScreen.dy) / pxPerMm - offsetYMm + designCenterY,
      );
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({
    required this.horizontal,
    required this.viewport,
    required this.cursorMm,
    required this.bgColor,
    required this.fgColor,
    required this.borderColor,
    required this.accentColor,
  });

  final bool horizontal;
  final _StudioViewport viewport;
  final Offset? cursorMm;
  final Color bgColor;
  final Color fgColor;
  final Color borderColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = bgColor);
    final borderPaint = Paint()
      ..color = borderColor
      ..strokeWidth = 1.0;
    final tickPaint = Paint()
      ..color = fgColor.withValues(alpha: 0.65)
      ..strokeWidth = 1.0;

    final pxPerMm = viewport.pxPerMm;
    final majorStep = pxPerMm < 1.8
        ? 50.0
        : pxPerMm < 4.0
            ? 20.0
            : 10.0;
    final minorStep = majorStep / 2.0;

    final length = horizontal ? size.width : size.height;
    final origin =
        horizontal ? viewport.originScreen.dx : viewport.originScreen.dy;
    final minMm = (-origin / pxPerMm / minorStep).floor() * minorStep;
    final maxMm = ((length - origin) / pxPerMm / minorStep).ceil() * minorStep;

    for (var mm = minMm; mm <= maxMm; mm += minorStep) {
      final pos = origin + mm * pxPerMm;
      if (pos < 0 || pos > length) continue;
      final isMajor = ((mm / majorStep).roundToDouble() - (mm / majorStep)).abs() < 1e-4;
      final tickLen = isMajor ? 8.0 : 4.0;

      if (horizontal) {
        canvas.drawLine(
          Offset(pos, size.height - tickLen),
          Offset(pos, size.height),
          tickPaint,
        );
        if (isMajor) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${mm.round()}',
              style: TextStyle(fontSize: 9, color: fgColor),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(pos + 2, 2));
        }
      } else {
        canvas.drawLine(
          Offset(size.width - tickLen, pos),
          Offset(size.width, pos),
          tickPaint,
        );
        if (isMajor) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${mm.round()}',
              style: TextStyle(fontSize: 8.5, color: fgColor),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas.save();
          canvas.translate(2, pos + tp.width + 2);
          canvas.rotate(-math.pi * 0.5);
          tp.paint(canvas, Offset.zero);
          canvas.restore();
        }
      }
    }

    // Live cursor marker tick
    if (cursorMm != null) {
      final markerPaint = Paint()
        ..color = accentColor
        ..strokeWidth = 1.6;
      if (horizontal) {
        final px = origin + cursorMm!.dx * pxPerMm;
        if (px >= 0 && px <= size.width) {
          canvas.drawLine(Offset(px, 0), Offset(px, size.height), markerPaint);
        }
      } else {
        final py = origin + cursorMm!.dy * pxPerMm;
        if (py >= 0 && py <= size.height) {
          canvas.drawLine(Offset(0, py), Offset(size.width, py), markerPaint);
        }
      }
    }

    if (horizontal) {
      canvas.drawLine(
        Offset(0, size.height - 0.5),
        Offset(size.width, size.height - 0.5),
        borderPaint,
      );
    } else {
      canvas.drawLine(
        Offset(size.width - 0.5, 0),
        Offset(size.width - 0.5, size.height),
        borderPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter oldDelegate) {
    return oldDelegate.viewport.pxPerMm != viewport.pxPerMm ||
        oldDelegate.viewport.originScreen != viewport.originScreen ||
        oldDelegate.cursorMm != cursorMm ||
        oldDelegate.bgColor != bgColor ||
        oldDelegate.fgColor != fgColor;
  }
}

class _StudioCanvasPainter extends CustomPainter {
  _StudioCanvasPainter({
    required this.viewport,
    required this.cachedStitchImage,
    required this.cachedImageBoundsMm,
    required this.visibleObjects,
    this.itemsById = const {},
    required this.selectedIds,
    required this.hoopLabel,
    required this.hoopOverflow,
    required this.lightFabric,
    required this.showGrid,
    required this.gridSpacingMm,
    required this.smartGuides,
    required this.snapIndicatorDesignMm,
    required this.showHoop,
    required this.isVectorMode,
    required this.showVectors,
    required this.showNodes,
    required this.selectedNodeHandle,
    required this.activeNodeHandle,
    required this.hoveredSegmentTarget,
    required this.selectionBox,
    required this.eraserCenter,
    required this.eraserRadiusPx,
    this.knifeStartDesignMm,
    this.knifeCurrentDesignMm,
    this.pencilStrokeDesignMm = const [],
    this.pencilNearClose = false,
    this.pathEraserStrokeDesignMm = const [],
    this.pathEraserHoverLocal,
    this.pathEraserRadiusMm = 2.0,
    required this.activeDrawTool,
    required this.draftPoints,
    required this.bezierDraftAnchors,
    required this.hoveringBezierClose,
    required this.selectedBezierPaths,
    required this.drawHoverDesignMm,
    required this.drawColor,
    required this.drawSatinWidthMm,
    required this.shapePreviewPoints,
    required this.shapePreviewBoundsMm,
    required this.shapePreviewLabel,
    required this.simulatorVisible,
    required this.simulatorTimeline,
    required this.simulatorStitchNotifier,
    required this.trueView,
    required this.showJumps,
    required this.showNeedleDrops,
    this.angleGizmo,
    this.draggingAngleGizmo = false,
    this.selectionHandles,
    this.activeSelectionHandle,
    this.selectionHandlePreviewLabel,
    this.wireframeMode = false,
    this.isInIsolationMode = false,
    this.isolatedIds = const {},
    this.artboards = const [],
    this.activeArtboardId,
    this.rulerGuides = const [],
  }) : super(repaint: simulatorVisible ? simulatorStitchNotifier : null);

  final _StudioViewport viewport;
  final ui.Image? cachedStitchImage;
  final Rect? cachedImageBoundsMm;
  final List<StudioObject> visibleObjects;
  final Map<String, StudioItem> itemsById;
  final Set<String> selectedIds;
  final String hoopLabel;
  final bool hoopOverflow;
  final bool lightFabric;
  final bool showGrid;
  final double gridSpacingMm;
  final List<SmartGuideLine> smartGuides;
  final Point2D? snapIndicatorDesignMm;
  final bool showHoop;
  final bool isVectorMode;
  final bool showVectors;
  final bool showNodes;
  final NodeHandleRef? selectedNodeHandle;
  final NodeHandleRef? activeNodeHandle;
  final SegmentInsertTarget? hoveredSegmentTarget;
  final Rect? selectionBox;
  final Offset? eraserCenter;
  final double eraserRadiusPx;
  final Offset? knifeStartDesignMm;
  final Offset? knifeCurrentDesignMm;
  final List<Offset> pencilStrokeDesignMm;
  final bool pencilNearClose;
  final List<Offset> pathEraserStrokeDesignMm;
  final Offset? pathEraserHoverLocal;
  final double pathEraserRadiusMm;
  final StudioTool? activeDrawTool;
  final List<Point2D> draftPoints;
  final List<BezierAnchor> bezierDraftAnchors;
  final bool hoveringBezierClose;
  final Map<String, StudioBezierPath> selectedBezierPaths;
  final Offset? drawHoverDesignMm;
  final Color drawColor;
  final double drawSatinWidthMm;
  final List<Point2D>? shapePreviewPoints;
  final Rect? shapePreviewBoundsMm;
  final String? shapePreviewLabel;
  final bool simulatorVisible;
  final SimulatorTimeline simulatorTimeline;
  final ValueListenable<int> simulatorStitchNotifier;
  final bool trueView;
  final bool showJumps;
  final bool showNeedleDrops;
  final ({String objectId, Point2D center, Offset pA, Offset pB, double angleDeg})?
      angleGizmo;
  final bool draggingAngleGizmo;
  final _SelectionBoxHandleSet? selectionHandles;
  final _SelectionHandleKind? activeSelectionHandle;
  final String? selectionHandlePreviewLabel;
  final bool wireframeMode;
  final bool isInIsolationMode;
  final Set<String> isolatedIds;
  final List<StudioArtboard> artboards;
  final String? activeArtboardId;
  final List<RulerGuide> rulerGuides;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final pxPerMm = viewport.pxPerMm;

    // 1. Millimeter grid (configurable spacing with automatic zoom coarsening)
    if (showGrid && pxPerMm > 0.5) {
      var step = math.max(1.0, gridSpacingMm);
      while (step * pxPerMm < 6.0 && step < 100.0) {
        step *= step == 2.0 ? 2.5 : 2.0;
      }
      final majorStep = step <= 2.0
          ? 10.0
          : step <= 5.0
              ? 25.0
              : 50.0;
      final minorPaint = Paint()
        ..color =
            lightFabric ? const Color(0xFFE0E0D8) : const Color(0xFF1F2A35)
        ..strokeWidth = 0.8;
      final majorPaint = Paint()
        ..color =
            lightFabric ? const Color(0xFFCBCBC0) : const Color(0xFF2D3C4A)
        ..strokeWidth = 1.2;

      final minX = (-viewport.originScreen.dx / pxPerMm / step).floor() * step;
      final maxX =
          ((size.width - viewport.originScreen.dx) / pxPerMm / step).ceil() *
              step;
      final minY = (-viewport.originScreen.dy / pxPerMm / step).floor() * step;
      final maxY =
          ((size.height - viewport.originScreen.dy) / pxPerMm / step).ceil() *
              step;

      for (var x = minX; x <= maxX; x += step) {
        final sx = viewport.hoopMmToScreen(x, 0).dx;
        final isMajor = ((x / majorStep).roundToDouble() - (x / majorStep)).abs() < 1e-4;
        canvas.drawLine(
          Offset(sx, 0),
          Offset(sx, size.height),
          isMajor ? majorPaint : minorPaint,
        );
      }
      for (var y = minY; y <= maxY; y += step) {
        final sy = viewport.hoopMmToScreen(0, y).dy;
        final isMajor = ((y / majorStep).roundToDouble() - (y / majorStep)).abs() < 1e-4;
        canvas.drawLine(
          Offset(0, sy),
          Offset(size.width, sy),
          isMajor ? majorPaint : minorPaint,
        );
      }

      // Crosshair at hoop center (0, 0)
      final axisPaint = Paint()
        ..color =
            lightFabric ? const Color(0xFFB4B4A8) : const Color(0xFF3A4E61)
        ..strokeWidth = 1.0;
      canvas.drawLine(
        Offset(viewport.originScreen.dx, viewport.originScreen.dy - 8),
        Offset(viewport.originScreen.dx, viewport.originScreen.dy + 8),
        axisPaint,
      );
      canvas.drawLine(
        Offset(viewport.originScreen.dx - 8, viewport.originScreen.dy),
        Offset(viewport.originScreen.dx + 8, viewport.originScreen.dy),
        axisPaint,
      );
    }

    // 2. Centered machine hoop outline
    if (showHoop) {
      final hoopRect = Rect.fromCenter(
        center: viewport.originScreen,
        width: viewport.hoopWidthMm * pxPerMm,
        height: viewport.hoopHeightMm * pxPerMm,
      );
      final warningColor =
          lightFabric ? const Color(0xFFDC2626) : const Color(0xFFF87171);
      final hoopPaint = Paint()
        ..color = hoopOverflow
            ? warningColor
            : lightFabric
                ? const Color(0xFF8A97A4)
                : const Color(0xFF476074)
        ..style = PaintingStyle.stroke
        ..strokeWidth = hoopOverflow ? 2.2 : 1.6;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          hoopRect,
          Radius.circular(math.max(4.0, 4.0 * pxPerMm)),
        ),
        hoopPaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: hoopLabel,
          style: TextStyle(
            color: hoopOverflow
                ? warningColor
                : lightFabric
                    ? const Color(0xFF64748B)
                    : const Color(0xFF7B94A8),
            fontSize: 11,
            fontWeight: hoopOverflow ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(hoopRect.left + 8, hoopRect.top - 18));
    }

    // 2b. Multiple Artboards frames & labels (when configured)
    for (final ab in artboards) {
      final isActive = ab.id == activeArtboardId;
      final tl = viewport.hoopMmToScreen(ab.minX, ab.minY);
      final br = viewport.hoopMmToScreen(ab.maxX, ab.maxY);
      final abRect = Rect.fromPoints(tl, br);
      canvas.drawRect(
        abRect,
        Paint()
          ..color = isActive
              ? const Color(0xFF06B6D4)
              : (lightFabric
                  ? const Color(0xFF94A3B8)
                  : const Color(0xFF64748B))
          ..style = PaintingStyle.stroke
          ..strokeWidth = isActive ? 2.0 : 1.2,
      );
      final abLabel = TextPainter(
        text: TextSpan(
          text: '${ab.name} (${ab.widthMm.round()}×${ab.heightMm.round()})',
          style: TextStyle(
            color: isActive ? const Color(0xFF06B6D4) : const Color(0xFF64748B),
            fontSize: 10.5,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      abLabel.paint(canvas, Offset(abRect.left + 4, abRect.top - 15));
    }

    // 2c. Custom Ruler Guides
    if (rulerGuides.isNotEmpty) {
      final gp = Paint()
        ..color = const Color(0xCC06B6D4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0;
      for (final g in rulerGuides) {
        if (g.isHorizontal) {
          final p = viewport.hoopMmToScreen(0.0, g.coordHoopMm);
          canvas.drawLine(Offset(0, p.dy), Offset(size.width, p.dy), gp);
        } else {
          final p = viewport.hoopMmToScreen(g.coordHoopMm, 0.0);
          canvas.drawLine(Offset(p.dx, 0), Offset(p.dx, size.height), gp);
        }
      }
    }

    // 3. Stitches OR live Vector appearance / Wireframe rendering
    if (wireframeMode) {
      _paintWireframeObjects(canvas);
    } else if (simulatorVisible && simulatorTimeline.totalStitches > 0) {
      _paintSimulatedStitches(canvas, simulatorStitchNotifier.value);
    } else if (isVectorMode) {
      _paintVectorObjects(canvas);
    } else {
      final img = cachedStitchImage;
      final imgBounds = cachedImageBoundsMm;
      if (img != null && imgBounds != null) {
        final src = Rect.fromLTWH(
          0,
          0,
          img.width.toDouble(),
          img.height.toDouble(),
        );
        final topLeft =
            viewport.designMmToScreen(imgBounds.left, imgBounds.top);
        final bottomRight =
            viewport.designMmToScreen(imgBounds.right, imgBounds.bottom);
        final dst = Rect.fromPoints(topLeft, bottomRight);
        canvas.drawImageRect(
          img,
          src,
          dst,
          Paint()..filterQuality = FilterQuality.medium,
        );
      }
    }

    // 4. Optional vector outlines overlay
    if (showVectors) {
      for (final obj in visibleObjects) {
        final p = Paint()
          ..color = Color.fromARGB(160, obj.colorR, obj.colorG, obj.colorB)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        for (final poly in obj.polygons) {
          _drawPolyline(canvas, poly.outer, p, closed: !isOpenPolygon(poly));
          for (final hole in poly.holes) {
            _drawPolyline(canvas, hole.points, p, closed: true);
          }
        }
        final sr = obj.satinRails;
        if (sr != null) {
          _drawPolyline(canvas, sr.railA, p, closed: false);
          _drawPolyline(canvas, sr.railB, p, closed: false);
          for (final rung in sr.rungs) {
            _drawPolyline(canvas, rung.points, p, closed: false);
          }
        }
      }
    }

    // 5. Selection cyan halos + optional node-edit vertices
    if (selectedIds.isNotEmpty) {
      final haloPaint = Paint()
        ..color = const Color(0x6606B6D4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.0
        ..strokeJoin = StrokeJoin.round;
      final linePaint = Paint()
        ..color = const Color(0xFF06B6D4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round;
      final nodeFill = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.fill;
      final nodeStroke = Paint()
        ..color = const Color(0xFF0891B2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      final activeFill = Paint()
        ..color = const Color(0xFF14B8A6)
        ..style = PaintingStyle.fill;
      final activeStroke = Paint()
        ..color = const Color(0xFF042F2E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8;
      final selectedFill = Paint()
        ..color = const Color(0xFFF59E0B)
        ..style = PaintingStyle.fill;
      final selectedStroke = Paint()
        ..color = const Color(0xFF0F172A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8;
      final selectedHalo = Paint()
        ..color = const Color(0x55F59E0B)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0;

      void drawNodeSquare(Point2D pt, NodeHandleRef ref) {
        final s = viewport.designMmToScreen(pt.x, pt.y);
        final isSelected = selectedNodeHandle == ref;
        final isActive = activeNodeHandle == ref;
        if (isSelected) {
          final rect = Rect.fromCenter(center: s, width: 10.0, height: 10.0);
          canvas.drawRect(rect.inflate(2.5), selectedHalo);
          canvas.drawRect(rect, selectedFill);
          canvas.drawRect(rect, selectedStroke);
        } else {
          final sz = isActive ? 8.5 : 6.0;
          final rect = Rect.fromCenter(center: s, width: sz, height: sz);
          canvas.drawRect(rect, isActive ? activeFill : nodeFill);
          canvas.drawRect(rect, isActive ? activeStroke : nodeStroke);
        }
      }

      for (final obj in visibleObjects) {
        if (!selectedIds.contains(obj.id)) continue;
        final bp = selectedBezierPaths[obj.id];
        if (bp != null && showNodes) {
          final curvePath = _buildBezierScreenPath(bp.anchors, closed: bp.closed);
          canvas.drawPath(curvePath, haloPaint);
          canvas.drawPath(curvePath, linePaint);
          _paintBezierHandles(
            canvas,
            bp.anchors,
            objectId: obj.id,
            drawAnchors: true,
          );
          continue;
        }
        for (var pi = 0; pi < obj.polygons.length; pi++) {
          final poly = obj.polygons[pi];
          final closed = !isOpenPolygon(poly);
          _drawPolyline(canvas, poly.outer, haloPaint, closed: closed);
          _drawPolyline(canvas, poly.outer, linePaint, closed: closed);
          for (final hole in poly.holes) {
            _drawPolyline(canvas, hole.points, haloPaint, closed: true);
            _drawPolyline(canvas, hole.points, linePaint, closed: true);
          }
          if (showNodes) {
            final stepO = nodeDisplayStep(poly.outer.length);
            for (var i = 0; i < poly.outer.length; i += stepO) {
              drawNodeSquare(
                poly.outer[i],
                NodeHandleRef(
                  objectId: obj.id,
                  target: NodeHandleTarget.outer,
                  polygonIndex: pi,
                  pointIndex: i,
                ),
              );
            }
            if (selectedNodeHandle != null &&
                selectedNodeHandle!.objectId == obj.id &&
                selectedNodeHandle!.target == NodeHandleTarget.outer &&
                selectedNodeHandle!.polygonIndex == pi &&
                selectedNodeHandle!.pointIndex >= 0 &&
                selectedNodeHandle!.pointIndex < poly.outer.length &&
                selectedNodeHandle!.pointIndex % stepO != 0) {
              drawNodeSquare(
                poly.outer[selectedNodeHandle!.pointIndex],
                selectedNodeHandle!,
              );
            }
            for (var hi = 0; hi < poly.holes.length; hi++) {
              final hole = poly.holes[hi];
              final stepH = nodeDisplayStep(hole.points.length);
              for (var i = 0; i < hole.points.length; i += stepH) {
                drawNodeSquare(
                  hole.points[i],
                  NodeHandleRef(
                    objectId: obj.id,
                    target: NodeHandleTarget.hole,
                    polygonIndex: pi,
                    holeIndex: hi,
                    pointIndex: i,
                  ),
                );
              }
              if (selectedNodeHandle != null &&
                  selectedNodeHandle!.objectId == obj.id &&
                  selectedNodeHandle!.target == NodeHandleTarget.hole &&
                  selectedNodeHandle!.polygonIndex == pi &&
                  selectedNodeHandle!.holeIndex == hi &&
                  selectedNodeHandle!.pointIndex >= 0 &&
                  selectedNodeHandle!.pointIndex < hole.points.length &&
                  selectedNodeHandle!.pointIndex % stepH != 0) {
                drawNodeSquare(
                  hole.points[selectedNodeHandle!.pointIndex],
                  selectedNodeHandle!,
                );
              }
            }
          }
        }
        final sr = obj.satinRails;
        if (sr != null) {
          _drawPolyline(canvas, sr.railA, haloPaint, closed: false);
          _drawPolyline(canvas, sr.railA, linePaint, closed: false);
          _drawPolyline(canvas, sr.railB, haloPaint, closed: false);
          _drawPolyline(canvas, sr.railB, linePaint, closed: false);
          for (final rung in sr.rungs) {
            final rungHalo = Paint()
              ..color = Colors.white.withValues(alpha: 0.78)
              ..strokeWidth = 3.2
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round;
            final rungPaint = Paint()
              ..color = const Color(0xFFF59E0B)
              ..strokeWidth = 1.8
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round;
            _drawPolyline(canvas, rung.points, rungHalo, closed: false);
            _drawPolyline(canvas, rung.points, rungPaint, closed: false);
          }
          if (showNodes) {
            final stepA = nodeDisplayStep(sr.railA.length);
            for (var i = 0; i < sr.railA.length; i += stepA) {
              drawNodeSquare(
                sr.railA[i],
                NodeHandleRef(
                  objectId: obj.id,
                  target: NodeHandleTarget.railA,
                  pointIndex: i,
                ),
              );
            }
            if (selectedNodeHandle != null &&
                selectedNodeHandle!.objectId == obj.id &&
                selectedNodeHandle!.target == NodeHandleTarget.railA &&
                selectedNodeHandle!.pointIndex >= 0 &&
                selectedNodeHandle!.pointIndex < sr.railA.length &&
                selectedNodeHandle!.pointIndex % stepA != 0) {
              drawNodeSquare(
                sr.railA[selectedNodeHandle!.pointIndex],
                selectedNodeHandle!,
              );
            }
            final stepB = nodeDisplayStep(sr.railB.length);
            for (var i = 0; i < sr.railB.length; i += stepB) {
              drawNodeSquare(
                sr.railB[i],
                NodeHandleRef(
                  objectId: obj.id,
                  target: NodeHandleTarget.railB,
                  pointIndex: i,
                ),
              );
            }
            if (selectedNodeHandle != null &&
                selectedNodeHandle!.objectId == obj.id &&
                selectedNodeHandle!.target == NodeHandleTarget.railB &&
                selectedNodeHandle!.pointIndex >= 0 &&
                selectedNodeHandle!.pointIndex < sr.railB.length &&
                selectedNodeHandle!.pointIndex % stepB != 0) {
              drawNodeSquare(
                sr.railB[selectedNodeHandle!.pointIndex],
                selectedNodeHandle!,
              );
            }
          }
        }
      }

      // Subtle preview dot on hovered edge segment in Node Edit mode.
      if (showNodes && hoveredSegmentTarget != null) {
        final pt = viewport.designMmToScreen(
          hoveredSegmentTarget!.projectedDesignMm.x,
          hoveredSegmentTarget!.projectedDesignMm.y,
        );
        canvas.drawCircle(
          pt,
          8.5,
          Paint()
            ..color = const Color(0x4414B8A6)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          pt,
          4.8,
          Paint()
            ..color = const Color(0xDD14B8A6)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          pt,
          4.8,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }

    // 5b. Manual drawing draft overlay (R / S / F)
    if (activeDrawTool != null && draftPoints.isNotEmpty) {
      _paintDrawDraft(canvas);
    }

    // 5b2. Pen / Bézier curve draft overlay (B)
    if (bezierDraftAnchors.isNotEmpty) {
      _paintBezierDraft(canvas);
    }

    // 5c. Vector shape primitive live drag preview (U / O / P / L)
    if (shapePreviewPoints != null &&
        shapePreviewPoints!.length >= 2 &&
        shapePreviewBoundsMm != null) {
      if (shapePreviewPoints!.length == 2) {
        final a = viewport.designMmToScreen(
          shapePreviewPoints![0].x,
          shapePreviewPoints![0].y,
        );
        final b = viewport.designMmToScreen(
          shapePreviewPoints![1].x,
          shapePreviewPoints![1].y,
        );
        canvas.drawLine(
          a,
          b,
          Paint()
            ..color = drawColor
            ..strokeWidth = 2.2
            ..strokeCap = StrokeCap.round,
        );
        if (shapePreviewLabel != null) {
          final tp = TextPainter(
            text: TextSpan(
              text: shapePreviewLabel,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5 - 16);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: mid,
                width: tp.width + 10,
                height: tp.height + 4,
              ),
              const Radius.circular(4),
            ),
            Paint()..color = const Color(0xDD0F172A),
          );
          tp.paint(
            canvas,
            Offset(mid.dx - tp.width * 0.5, mid.dy - tp.height * 0.5),
          );
        }
      } else {
        _paintShapePreview(canvas);
      }
    }

    // 6. Box-select marquee
    final box = selectionBox;
    if (box != null) {
      canvas.drawRect(
        box,
        Paint()
          ..color = const Color(0x2206B6D4)
          ..style = PaintingStyle.fill,
      );
      final bp = Paint()
        ..color = const Color(0xFF06B6D4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6;
      _drawDashedScreenLine(canvas, box.topLeft, box.topRight, bp);
      _drawDashedScreenLine(canvas, box.topRight, box.bottomRight, bp);
      _drawDashedScreenLine(canvas, box.bottomRight, box.bottomLeft, bp);
      _drawDashedScreenLine(canvas, box.bottomLeft, box.topLeft, bp);
    }

    // 7. Circular eraser brush cursor
    if (eraserCenter != null && eraserRadiusPx > 0) {
      canvas.drawCircle(
        eraserCenter!,
        eraserRadiusPx,
        Paint()
          ..color = const Color(0x24EF4444)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        eraserCenter!,
        eraserRadiusPx,
        Paint()
          ..color = const Color(0xFFEF4444)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // 7b. Knife / Scissors cut preview line
    if (knifeStartDesignMm != null && knifeCurrentDesignMm != null) {
      final p0 = viewport.designMmToScreen(
        knifeStartDesignMm!.dx,
        knifeStartDesignMm!.dy,
      );
      final p1 = viewport.designMmToScreen(
        knifeCurrentDesignMm!.dx,
        knifeCurrentDesignMm!.dy,
      );
      _drawDashedScreenLine(
        canvas,
        p0,
        p1,
        Paint()
          ..color = const Color(0xCC090D16)
          ..strokeWidth = 3.6
          ..strokeCap = StrokeCap.round,
      );
      _drawDashedScreenLine(
        canvas,
        p0,
        p1,
        Paint()
          ..color = const Color(0xFFFF2AD4)
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round,
      );
      final endFill = Paint()
        ..color = const Color(0xFFFF2AD4)
        ..style = PaintingStyle.fill;
      final endBorder = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      canvas.drawCircle(p0, 4.0, endFill);
      canvas.drawCircle(p0, 4.0, endBorder);
      canvas.drawCircle(p1, 4.0, endFill);
      canvas.drawCircle(p1, 4.0, endBorder);
    }

    // 7c. Pencil / Freehand live stroke preview
    if (pencilStrokeDesignMm.length >= 2) {
      final path = Path();
      final p0 = viewport.designMmToScreen(
        pencilStrokeDesignMm.first.dx,
        pencilStrokeDesignMm.first.dy,
      );
      path.moveTo(p0.dx, p0.dy);
      for (var i = 1; i < pencilStrokeDesignMm.length; i++) {
        final pi = viewport.designMmToScreen(
          pencilStrokeDesignMm[i].dx,
          pencilStrokeDesignMm[i].dy,
        );
        path.lineTo(pi.dx, pi.dy);
      }
      if (pencilNearClose) path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = drawColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      if (pencilNearClose) {
        canvas.drawCircle(
          p0,
          7.0,
          Paint()
            ..color = const Color(0xFF14B8A6)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
      }
    }

    // 7d. Path Eraser brush cursor & swept trail preview
    if (pathEraserStrokeDesignMm.isNotEmpty) {
      final rPx = math.max(4.0, pathEraserRadiusMm * viewport.pxPerMm);
      final trail = Path();
      final p0 = viewport.designMmToScreen(
        pathEraserStrokeDesignMm.first.dx,
        pathEraserStrokeDesignMm.first.dy,
      );
      trail.moveTo(p0.dx, p0.dy);
      for (var i = 1; i < pathEraserStrokeDesignMm.length; i++) {
        final pi = viewport.designMmToScreen(
          pathEraserStrokeDesignMm[i].dx,
          pathEraserStrokeDesignMm[i].dy,
        );
        trail.lineTo(pi.dx, pi.dy);
      }
      canvas.drawPath(
        trail,
        Paint()
          ..color = const Color(0x44EF4444)
          ..style = PaintingStyle.stroke
          ..strokeWidth = rPx * 2.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    if (pathEraserHoverLocal != null) {
      final rPx = math.max(4.0, pathEraserRadiusMm * viewport.pxPerMm);
      canvas.drawCircle(
        pathEraserHoverLocal!,
        rPx,
        Paint()
          ..color = const Color(0x22EF4444)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        pathEraserHoverLocal!,
        rPx,
        Paint()
          ..color = const Color(0xFFEF4444)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }

    // 8. Smart Guide alignment lines (amber origin, teal hoop center, cyan sibling)
    if (smartGuides.isNotEmpty) {
      for (final g in smartGuides) {
        final color = g.isOrigin
            ? const Color(0xDDF59E0B)
            : g.isHoopCenter
                ? const Color(0xDD14B8A6)
                : const Color(0xDD06B6D4);
        final gp = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = g.isOrigin ? 1.35 : (g.isHoopCenter ? 1.4 : 1.15);
        final a = g.isVertical
            ? viewport.hoopMmToScreen(g.coordHoopMm, g.startCrossHoopMm)
            : viewport.hoopMmToScreen(g.startCrossHoopMm, g.coordHoopMm);
        final b = g.isVertical
            ? viewport.hoopMmToScreen(g.coordHoopMm, g.endCrossHoopMm)
            : viewport.hoopMmToScreen(g.endCrossHoopMm, g.coordHoopMm);
        _drawDashedScreenLine(canvas, a, b, gp);
        // Tiny center diamond tick for clarity.
        final mid = Offset((a.dx + b.dx) * 0.5, (a.dy + b.dy) * 0.5);
        final diamond = Path()
          ..moveTo(mid.dx, mid.dy - 3.5)
          ..lineTo(mid.dx + 3.5, mid.dy)
          ..lineTo(mid.dx, mid.dy + 3.5)
          ..lineTo(mid.dx - 3.5, mid.dy)
          ..close();
        canvas.drawPath(diamond, Paint()..color = color);
      }
    }

    // 9. Active point/grid snap target indicator
    if (snapIndicatorDesignMm != null) {
      final sp = viewport.designMmToScreen(
        snapIndicatorDesignMm!.x,
        snapIndicatorDesignMm!.y,
      );
      canvas.drawCircle(
        sp,
        6.0,
        Paint()
          ..color = const Color(0xAA06B6D4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );
    }

    // 10. Interactive Variable Stitch Angle Gizmo (Bordado mode, single Tatami)
    final gizmo = angleGizmo;
    if (gizmo != null) {
      final halo = Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..strokeWidth = 4.0
        ..strokeCap = StrokeCap.round;
      final line = Paint()
        ..color = const Color(0xFF0D9488)
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(gizmo.pA, gizmo.pB, halo);
      canvas.drawLine(gizmo.pA, gizmo.pB, line);
      for (final p in [gizmo.pA, gizmo.pB]) {
        canvas.drawCircle(p, 6.0, Paint()..color = Colors.white);
        canvas.drawCircle(
          p,
          6.0,
          Paint()
            ..color = const Color(0xFF0D9488)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        canvas.drawCircle(
          p,
          draggingAngleGizmo ? 3.2 : 2.2,
          Paint()..color = const Color(0xFF0D9488),
        );
      }
      final mid = Offset(
        (gizmo.pA.dx + gizmo.pB.dx) * 0.5,
        (gizmo.pA.dy + gizmo.pB.dy) * 0.5,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${gizmo.angleDeg.round()}°',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pill = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(mid.dx, mid.dy - 14),
          width: tp.width + 10,
          height: tp.height + 4,
        ),
        const Radius.circular(4),
      );
      canvas.drawRRect(pill, Paint()..color = const Color(0xDD0F172A));
      tp.paint(canvas, Offset(mid.dx - tp.width * 0.5, mid.dy - 14 - tp.height * 0.5));
    }

    // 11. Per-object resize & rotate bounding-box handles
    final sh = selectionHandles;
    if (sh != null) {
      final boxPaint = Paint()
        ..color = const Color(0xFF06B6D4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25;
      _drawDashedScreenLine(canvas, sh.nw, sh.ne, boxPaint);
      _drawDashedScreenLine(canvas, sh.ne, sh.se, boxPaint);
      _drawDashedScreenLine(canvas, sh.se, sh.sw, boxPaint);
      _drawDashedScreenLine(canvas, sh.sw, sh.nw, boxPaint);

      // Stem + rotation handle knob
      canvas.drawLine(sh.topMid, sh.rotateKnob, boxPaint);
      final knobFill = Paint()
        ..color = activeSelectionHandle == _SelectionHandleKind.rotate
            ? const Color(0xFF06B6D4)
            : Colors.white
        ..style = PaintingStyle.fill;
      canvas.drawCircle(sh.rotateKnob, 5.5, knobFill);
      canvas.drawCircle(sh.rotateKnob, 5.5, boxPaint..strokeWidth = 1.6);

      // 4 corner resize squares
      final cornerEntries = [
        (_SelectionHandleKind.nw, sh.nw),
        (_SelectionHandleKind.ne, sh.ne),
        (_SelectionHandleKind.se, sh.se),
        (_SelectionHandleKind.sw, sh.sw),
      ];
      for (final (kind, pt) in cornerEntries) {
        final r = Rect.fromCenter(center: pt, width: 8.0, height: 8.0);
        canvas.drawRect(
          r,
          Paint()
            ..color = activeSelectionHandle == kind
                ? const Color(0xFF06B6D4)
                : Colors.white
            ..style = PaintingStyle.fill,
        );
        canvas.drawRect(r, boxPaint..strokeWidth = 1.5);
      }

      if (selectionHandlePreviewLabel != null) {
        final tp = TextPainter(
          text: TextSpan(
            text: selectionHandlePreviewLabel,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final center = Offset(sh.rect.center.dx, sh.rect.bottom + 18.0);
        final pill = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center,
            width: tp.width + 12,
            height: tp.height + 6,
          ),
          const Radius.circular(4),
        );
        canvas.drawRRect(pill, Paint()..color = const Color(0xDD0F172A));
        tp.paint(
          canvas,
          Offset(center.dx - tp.width * 0.5, center.dy - tp.height * 0.5),
        );
      }
    }
  }

  static StrokeCap _toFlutterCap(VectorStrokeCap cap) => switch (cap) {
        VectorStrokeCap.butt => StrokeCap.butt,
        VectorStrokeCap.round => StrokeCap.round,
        VectorStrokeCap.square => StrokeCap.square,
      };

  static StrokeJoin _toFlutterJoin(VectorStrokeJoin join) => switch (join) {
        VectorStrokeJoin.miter => StrokeJoin.miter,
        VectorStrokeJoin.round => StrokeJoin.round,
        VectorStrokeJoin.bevel => StrokeJoin.bevel,
      };

  static BlendMode _toFlutterBlendMode(VectorBlendMode bm) => switch (bm) {
        VectorBlendMode.normal => BlendMode.srcOver,
        VectorBlendMode.multiply => BlendMode.multiply,
        VectorBlendMode.screen => BlendMode.screen,
        VectorBlendMode.overlay => BlendMode.overlay,
        VectorBlendMode.darken => BlendMode.darken,
        VectorBlendMode.lighten => BlendMode.lighten,
        VectorBlendMode.difference => BlendMode.difference,
      };

  static Path _buildDashedPath(Path source, List<double> patternPx) {
    if (patternPx.isEmpty) return source;
    final out = Path();
    for (final metric in source.computeMetrics()) {
      var dist = 0.0;
      var draw = true;
      var idx = 0;
      while (dist < metric.length) {
        final len = math.max(0.5, patternPx[idx % patternPx.length]);
        final end = math.min(metric.length, dist + len);
        if (draw) {
          out.addPath(metric.extractPath(dist, end), Offset.zero);
        }
        dist = end;
        draw = !draw;
        idx++;
      }
    }
    return out;
  }

  static Shader _buildGradientShader(VectorGradient grad, Rect bounds) {
    final stops = grad.sortedStops;
    final colors = stops.map((s) => Color(s.argb)).toList(growable: false);
    final offsets = stops.map((s) => s.offset.clamp(0.0, 1.0)).toList(growable: false);
    if (grad.type == VectorGradientType.radial) {
      final cx = bounds.left + bounds.width * grad.centerX;
      final cy = bounds.top + bounds.height * grad.centerY;
      final r = math.max(1.0, math.max(bounds.width, bounds.height) * grad.radius);
      return ui.Gradient.radial(Offset(cx, cy), r, colors, offsets);
    }
    final rad = grad.angleDeg * math.pi / 180.0;
    final dx = math.cos(rad) * bounds.width * 0.5;
    final dy = math.sin(rad) * bounds.height * 0.5;
    return ui.Gradient.linear(
      Offset(bounds.center.dx - dx, bounds.center.dy - dy),
      Offset(bounds.center.dx + dx, bounds.center.dy + dy),
      colors,
      offsets,
    );
  }

  void _paintWireframeObjects(Canvas canvas) {
    final defaultColor =
        lightFabric ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0);
    for (final obj in visibleObjects) {
      final dimmed = isInIsolationMode && !isolatedIds.contains(obj.id);
      final p = Paint()
        ..color = (selectedIds.contains(obj.id)
                ? const Color(0xFF06B6D4)
                : defaultColor)
            .withValues(alpha: dimmed ? 0.22 : 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = selectedIds.contains(obj.id) ? 1.5 : 1.0;
      for (final poly in obj.polygons) {
        _drawPolyline(canvas, poly.outer, p, closed: !isOpenPolygon(poly));
        for (final h in poly.holes) {
          _drawPolyline(canvas, h.points, p, closed: true);
        }
      }
      final sr = obj.satinRails;
      if (sr != null) {
        _drawPolyline(canvas, sr.railA, p, closed: false);
        _drawPolyline(canvas, sr.railB, p, closed: false);
      }
    }
  }

  void _paintVectorObjects(Canvas canvas) {
    final pxPerMm = viewport.pxPerMm;
    for (final obj in visibleObjects) {
      final item = itemsById[obj.id];
      final fillColor = Color.fromARGB(255, obj.colorR, obj.colorG, obj.colorB);
      final isoFactor =
          isInIsolationMode && !isolatedIds.contains(obj.id) ? 0.22 : 1.0;
      final objOpacity = ((item?.opacity ?? 1.0) * isoFactor).clamp(0.0, 1.0);
      final objBlend = item?.blendMode ?? VectorBlendMode.normal;
      final useLayer = objOpacity < 0.999 || objBlend != VectorBlendMode.normal;

      final closedPath = Path()..fillType = PathFillType.evenOdd;
      var hasClosed = false;
      final openPath = Path();
      var hasOpen = false;

      for (final poly in obj.polygons) {
        if (isOpenPolygon(poly)) {
          if (poly.outer.length >= 2) {
            final p0 = viewport.designMmToScreen(
              poly.outer.first.x,
              poly.outer.first.y,
            );
            openPath.moveTo(p0.dx, p0.dy);
            for (var i = 1; i < poly.outer.length; i++) {
              final p = viewport.designMmToScreen(
                poly.outer[i].x,
                poly.outer[i].y,
              );
              openPath.lineTo(p.dx, p.dy);
            }
            hasOpen = true;
          }
        } else {
          final p0 = viewport.designMmToScreen(
            poly.outer.first.x,
            poly.outer.first.y,
          );
          closedPath.moveTo(p0.dx, p0.dy);
          for (var i = 1; i < poly.outer.length; i++) {
            final p = viewport.designMmToScreen(
              poly.outer[i].x,
              poly.outer[i].y,
            );
            closedPath.lineTo(p.dx, p.dy);
          }
          closedPath.close();
          for (final hole in poly.holes) {
            if (hole.points.length < 3) continue;
            final h0 = viewport.designMmToScreen(
              hole.points.first.x,
              hole.points.first.y,
            );
            closedPath.moveTo(h0.dx, h0.dy);
            for (var i = 1; i < hole.points.length; i++) {
              final p = viewport.designMmToScreen(
                hole.points[i].x,
                hole.points[i].y,
              );
              closedPath.lineTo(p.dx, p.dy);
            }
            closedPath.close();
          }
          hasClosed = true;
        }
      }

      if (useLayer) {
        final layerBounds = (hasClosed
                ? closedPath.getBounds()
                : (hasOpen ? openPath.getBounds() : Rect.zero))
            .inflate(24.0);
        canvas.saveLayer(
          layerBounds,
          Paint()
            ..color = Color.fromRGBO(0, 0, 0, objOpacity)
            ..blendMode = _toFlutterBlendMode(objBlend),
        );
      }

      void drawStyledStroke(
        Path path, {
        required Color color,
        required double widthMm,
        required VectorStrokeCap cap,
        required VectorStrokeJoin join,
        required VectorStrokeAlign align,
        required List<double> dashMm,
        required double entryOpacity,
        required VectorBlendMode entryBlend,
        required bool isClosedPath,
      }) {
        final screenWidth = math.max(1.0, widthMm * pxPerMm);
        final dashPx = dashMm.map((d) => math.max(1.0, d * pxPerMm)).toList();
        final drawPath = dashPx.isEmpty ? path : _buildDashedPath(path, dashPx);
        final paint = Paint()
          ..color = color.withValues(alpha: entryOpacity.clamp(0.0, 1.0))
          ..blendMode = _toFlutterBlendMode(entryBlend)
          ..style = PaintingStyle.stroke
          ..strokeWidth =
              isClosedPath && align != VectorStrokeAlign.center
                  ? screenWidth * 2.0
                  : screenWidth
          ..strokeCap = _toFlutterCap(cap)
          ..strokeJoin = _toFlutterJoin(join);

        if (isClosedPath && align == VectorStrokeAlign.inside) {
          canvas.save();
          canvas.clipPath(path);
          canvas.drawPath(drawPath, paint);
          canvas.restore();
        } else if (isClosedPath && align == VectorStrokeAlign.outside) {
          canvas.save();
          final clipOut = Path.combine(
            PathOperation.difference,
            Path()..addRect(path.getBounds().inflate(screenWidth * 3.0 + 4.0)),
            path,
          );
          canvas.clipPath(clipOut);
          canvas.drawPath(drawPath, paint);
          canvas.restore();
        } else {
          canvas.drawPath(drawPath, paint);
        }
      }

      final stack = item?.appearanceStack ?? const <AppearanceStackEntry>[];
      if (stack.isNotEmpty) {
        final bounds = hasClosed
            ? closedPath.getBounds()
            : (hasOpen ? openPath.getBounds() : Rect.zero);
        for (final entry in stack) {
          if (!entry.visible) continue;
          if (entry.kind == AppearanceEntryKind.fill && hasClosed) {
            final paint = Paint()
              ..style = PaintingStyle.fill
              ..blendMode = _toFlutterBlendMode(entry.blendMode);
            if (entry.gradient != null) {
              paint
                ..shader = _buildGradientShader(entry.gradient!, bounds)
                ..color = Color.fromRGBO(255, 255, 255, entry.opacity);
            } else {
              paint.color = Color(entry.colorArgb)
                  .withValues(alpha: entry.opacity.clamp(0.0, 1.0));
            }
            canvas.drawPath(closedPath, paint);
          } else if (entry.kind == AppearanceEntryKind.stroke) {
            if (hasClosed) {
              drawStyledStroke(
                closedPath,
                color: Color(entry.colorArgb),
                widthMm: entry.strokeWidthMm,
                cap: entry.strokeCap,
                join: entry.strokeJoin,
                align: entry.strokeAlign,
                dashMm: entry.dashPattern,
                entryOpacity: entry.opacity,
                entryBlend: entry.blendMode,
                isClosedPath: true,
              );
            }
            if (hasOpen) {
              drawStyledStroke(
                openPath,
                color: Color(entry.colorArgb),
                widthMm: entry.strokeWidthMm,
                cap: entry.strokeCap,
                join: entry.strokeJoin,
                align: VectorStrokeAlign.center,
                dashMm: entry.dashPattern,
                entryOpacity: entry.opacity,
                entryBlend: entry.blendMode,
                isClosedPath: false,
              );
            }
          }
        }
      } else {
        final hasStroke = obj.strokeColorIndex != null && obj.strokeWidthMm > 0.0;
        final cap = item?.strokeCap ?? VectorStrokeCap.round;
        final join = item?.strokeJoin ?? VectorStrokeJoin.round;
        final align = item?.strokeAlign ?? VectorStrokeAlign.center;
        final dashMm = item?.strokeDashPattern ?? const <double>[];
        final grad = item?.fillGradient;

        if (hasClosed) {
          if (obj.hasFill) {
            final fp = Paint()..style = PaintingStyle.fill;
            if (grad != null) {
              fp.shader = _buildGradientShader(grad, closedPath.getBounds());
            } else {
              fp.color = fillColor;
            }
            canvas.drawPath(closedPath, fp);
          }
          if (hasStroke) {
            drawStyledStroke(
              closedPath,
              color: Color(BrotherPalette.byIndex(obj.strokeColorIndex!).argb),
              widthMm: obj.strokeWidthMm,
              cap: cap,
              join: join,
              align: align,
              dashMm: dashMm,
              entryOpacity: 1.0,
              entryBlend: VectorBlendMode.normal,
              isClosedPath: true,
            );
          }
        }

        if (hasOpen) {
          final color = hasStroke
              ? Color(BrotherPalette.byIndex(obj.strokeColorIndex!).argb)
              : fillColor;
          drawStyledStroke(
            openPath,
            color: color,
            widthMm: hasStroke ? obj.strokeWidthMm : 0.4,
            cap: cap,
            join: join,
            align: VectorStrokeAlign.center,
            dashMm: dashMm,
            entryOpacity: 1.0,
            entryBlend: VectorBlendMode.normal,
            isClosedPath: false,
          );
        }
      }

      final sr = obj.satinRails;
      if (sr != null) {
        final hasStroke = obj.strokeColorIndex != null && obj.strokeWidthMm > 0.0;
        final rp = Paint()
          ..color = hasStroke
              ? Color(BrotherPalette.byIndex(obj.strokeColorIndex!).argb)
              : fillColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = hasStroke
              ? math.max(1.0, obj.strokeWidthMm * pxPerMm)
              : math.max(1.2, 0.4 * pxPerMm)
          ..strokeCap = _toFlutterCap(item?.strokeCap ?? VectorStrokeCap.round)
          ..strokeJoin = _toFlutterJoin(item?.strokeJoin ?? VectorStrokeJoin.round);
        _drawPolyline(canvas, sr.railA, rp, closed: false);
        _drawPolyline(canvas, sr.railB, rp, closed: false);
      }

      if (useLayer) {
        canvas.restore();
      }
    }
  }

  void _paintSimulatedStitches(Canvas canvas, int rawCurrent) {
    final current = rawCurrent.clamp(0, simulatorTimeline.totalStitches);
    final pxPerMm = viewport.pxPerMm;
    final origin = viewport.designMmToScreen(0, 0);

    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(pxPerMm, pxPerMm);

    final needleDropPaint = Paint()
      ..color = (lightFabric ? Colors.black : Colors.white)
          .withValues(alpha: 0.65)
      ..strokeWidth = 0.24
      ..strokeCap = StrokeCap.round;

    final travelSegments = showJumps ? <_TravelOverlaySegment>[] : null;

    var remaining = current;
    for (final slice in simulatorTimeline.blocks) {
      if (remaining <= 0) break;
      final blockStitches = slice.endStitch - slice.startStitch;
      if (blockStitches <= 0) continue;

      final take = math.min(remaining, blockStitches);
      final maxCmdIdx = slice.cmdIndexForStitch[take - 1];
      remaining -= take;

      final baseColor = Color(slice.argb);
      final hsl = HSLColor.fromColor(baseColor);
      final underlayPath = Path();
      final bodyPath = Path();
      final shadowPath = Path();
      final sheenPath = Path();
      final needleCoords = showNeedleDrops ? <double>[] : null;

      bool hasPrev = false;
      double prevX = 0.0;
      double prevY = 0.0;
      for (var i = 0; i <= maxCmdIdx; i++) {
        final x = slice.coordsMm[2 * i];
        final y = slice.coordsMm[2 * i + 1];
        final cmd = slice.commands[i];

        if (cmd == 0 || cmd == 3) {
          final isUnderlay = cmd == 3;
          if (hasPrev) {
            if (isUnderlay) {
              underlayPath.moveTo(prevX, prevY);
              underlayPath.lineTo(x, y);
            } else {
              bodyPath.moveTo(prevX, prevY);
              bodyPath.lineTo(x, y);
              if (trueView) {
                shadowPath.moveTo(prevX + 0.03, prevY + 0.05);
                shadowPath.lineTo(x + 0.03, y + 0.05);
                final dx = x - prevX;
                final dy = y - prevY;
                sheenPath.moveTo(prevX + dx * 0.18, prevY + dy * 0.18);
                sheenPath.lineTo(prevX + dx * 0.82, prevY + dy * 0.82);
              }
            }
          }
          if (needleCoords != null && !isUnderlay) {
            needleCoords.add(x);
            needleCoords.add(y);
          }
        } else if (travelSegments != null && hasPrev) {
          travelSegments.add(
            _TravelOverlaySegment(
              x0: prevX,
              y0: prevY,
              x1: x,
              y1: y,
              isTrim: cmd == 2,
            ),
          );
        }
        prevX = x;
        prevY = y;
        hasPrev = true;
      }

      if (!trueView || showNeedleDrops) {
        final underlayColor = hsl
            .withLightness((hsl.lightness - 0.18).clamp(0.0, 1.0))
            .toColor()
            .withValues(alpha: trueView ? 0.24 : 0.45);
        canvas.drawPath(
          underlayPath,
          Paint()
            ..color = underlayColor
            ..strokeWidth = 0.16
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      }

      if (trueView) {
        canvas.drawPath(
          shadowPath,
          Paint()
            ..color = hsl
                .withLightness((hsl.lightness - 0.24).clamp(0.0, 1.0))
                .toColor()
                .withValues(alpha: 0.36)
            ..strokeWidth = 0.42
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
        canvas.drawPath(
          bodyPath,
          Paint()
            ..color = baseColor
            ..strokeWidth = 0.38
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
        canvas.drawPath(
          sheenPath,
          Paint()
            ..color = hsl
                .withLightness((hsl.lightness + 0.26).clamp(0.0, 1.0))
                .toColor()
                .withValues(alpha: 0.32)
            ..strokeWidth = 0.10
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      } else {
        canvas.drawPath(
          bodyPath,
          Paint()
            ..color = baseColor
            ..strokeWidth = 0.24
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..style = PaintingStyle.stroke,
        );
      }

      if (needleCoords != null && needleCoords.isNotEmpty) {
        canvas.drawRawPoints(
          ui.PointMode.points,
          Float32List.fromList(needleCoords),
          needleDropPaint,
        );
      }
    }

    if (travelSegments != null && travelSegments.isNotEmpty) {
      _paintHighContrastTravelOverlay(canvas, travelSegments);
    }

    canvas.restore();

    // Crisp screen-space needle crosshair at the current stitch position.
    if (current > 0) {
      final info = simulatorTimeline.cursorAt(current);
      if (info != null) {
        final pos = viewport.designMmToScreen(info.needleX, info.needleY);
        final halo = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.2;
        final ring = Paint()
          ..color = const Color(0xFF0F172A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6;
        final cross = Paint()
          ..color = const Color(0xFF0D9488)
          ..strokeWidth = 1.6;
        canvas.drawLine(
          Offset(pos.dx - 11, pos.dy),
          Offset(pos.dx + 11, pos.dy),
          halo,
        );
        canvas.drawLine(
          Offset(pos.dx, pos.dy - 11),
          Offset(pos.dx, pos.dy + 11),
          halo,
        );
        canvas.drawLine(
          Offset(pos.dx - 11, pos.dy),
          Offset(pos.dx + 11, pos.dy),
          cross,
        );
        canvas.drawLine(
          Offset(pos.dx, pos.dy - 11),
          Offset(pos.dx, pos.dy + 11),
          cross,
        );
        canvas.drawCircle(pos, 6.0, halo);
        canvas.drawCircle(pos, 6.0, ring);
        canvas.drawCircle(pos, 3.5, Paint()..color = Color(info.argb));
      }
    }
  }

  Path _buildBezierScreenPath(
    List<BezierAnchor> anchors, {
    required bool closed,
  }) {
    final path = Path();
    if (anchors.isEmpty) return path;
    final start =
        viewport.designMmToScreen(anchors.first.position.x, anchors.first.position.y);
    path.moveTo(start.dx, start.dy);
    final segCount = closed ? anchors.length : anchors.length - 1;
    for (var i = 0; i < segCount; i++) {
      final a = anchors[i];
      final b = anchors[(i + 1) % anchors.length];
      final c1 = a.outHandle ?? a.position;
      final c2 = b.inHandle ?? b.position;
      final s1 = viewport.designMmToScreen(c1.x, c1.y);
      final s2 = viewport.designMmToScreen(c2.x, c2.y);
      final s3 = viewport.designMmToScreen(b.position.x, b.position.y);
      path.cubicTo(s1.dx, s1.dy, s2.dx, s2.dy, s3.dx, s3.dy);
    }
    if (closed) {
      path.close();
    }
    return path;
  }

  void _paintBezierHandles(
    Canvas canvas,
    List<BezierAnchor> anchors, {
    required String? objectId,
    required bool drawAnchors,
  }) {
    final handleLine = Paint()
      ..color = const Color(0xBB0891B2)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    final handleFill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final handleStroke = Paint()
      ..color = const Color(0xFF0D9488)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final activeHandleFill = Paint()
      ..color = const Color(0xFF14B8A6)
      ..style = PaintingStyle.fill;
    final anchorFill = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    final anchorStroke = Paint()
      ..color = const Color(0xFF0F766E)
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke;
    final selectedAnchorFill = Paint()
      ..color = const Color(0xFFF59E0B)
      ..style = PaintingStyle.fill;

    for (var i = 0; i < anchors.length; i++) {
      final a = anchors[i];
      final pPos = viewport.designMmToScreen(a.position.x, a.position.y);

      if (a.inHandle != null) {
        final hIn = viewport.designMmToScreen(a.inHandle!.x, a.inHandle!.y);
        canvas.drawLine(pPos, hIn, handleLine);
        final ref = objectId == null
            ? null
            : NodeHandleRef(
                objectId: objectId,
                target: NodeHandleTarget.bezierInHandle,
                pointIndex: i,
              );
        final isSel = ref != null &&
            (selectedNodeHandle == ref || activeNodeHandle == ref);
        canvas.drawCircle(hIn, isSel ? 5.0 : 4.0, isSel ? activeHandleFill : handleFill);
        canvas.drawCircle(hIn, isSel ? 5.0 : 4.0, handleStroke);
      }

      if (a.outHandle != null) {
        final hOut = viewport.designMmToScreen(a.outHandle!.x, a.outHandle!.y);
        canvas.drawLine(pPos, hOut, handleLine);
        final ref = objectId == null
            ? null
            : NodeHandleRef(
                objectId: objectId,
                target: NodeHandleTarget.bezierOutHandle,
                pointIndex: i,
              );
        final isSel = ref != null &&
            (selectedNodeHandle == ref || activeNodeHandle == ref);
        canvas.drawCircle(hOut, isSel ? 5.0 : 4.0, isSel ? activeHandleFill : handleFill);
        canvas.drawCircle(hOut, isSel ? 5.0 : 4.0, handleStroke);
      }

      if (drawAnchors) {
        final ref = objectId == null
            ? null
            : NodeHandleRef(
                objectId: objectId,
                target: NodeHandleTarget.bezierAnchor,
                pointIndex: i,
              );
        final isSel = ref != null && selectedNodeHandle == ref;
        final isAct = ref != null && activeNodeHandle == ref;
        final sz = isSel ? 9.5 : (isAct ? 8.5 : 7.0);
        final rect = Rect.fromCenter(center: pPos, width: sz, height: sz);
        canvas.drawRect(
          rect,
          isSel ? selectedAnchorFill : (isAct ? activeHandleFill : anchorFill),
        );
        canvas.drawRect(rect, anchorStroke);
      }
    }
  }

  void _paintBezierDraft(Canvas canvas) {
    final anchors = bezierDraftAnchors;
    if (anchors.isEmpty) return;

    final path = _buildBezierScreenPath(anchors, closed: false);
    if (anchors.length >= 3) {
      final fillPath = _buildBezierScreenPath(anchors, closed: true);
      canvas.drawPath(
        fillPath,
        Paint()
          ..color = drawColor.withValues(alpha: 0.16)
          ..style = PaintingStyle.fill,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF0D9488)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Live cubic preview from last anchor to hover cursor.
    if (drawHoverDesignMm != null) {
      final last = anchors.last;
      final s0 = viewport.designMmToScreen(last.position.x, last.position.y);
      final c1 = last.outHandle ?? last.position;
      final s1 = viewport.designMmToScreen(c1.x, c1.y);
      final targetMm = hoveringBezierClose
          ? Offset(anchors.first.position.x, anchors.first.position.y)
          : drawHoverDesignMm!;
      final s3 = viewport.designMmToScreen(targetMm.dx, targetMm.dy);
      final s2 = (hoveringBezierClose && anchors.first.inHandle != null)
          ? viewport.designMmToScreen(
              anchors.first.inHandle!.x,
              anchors.first.inHandle!.y,
            )
          : s3;
      final preview = Path()
        ..moveTo(s0.dx, s0.dy)
        ..cubicTo(s1.dx, s1.dy, s2.dx, s2.dy, s3.dx, s3.dy);
      canvas.drawPath(
        preview,
        Paint()
          ..color = const Color(0xAA0D9488)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    _paintBezierHandles(canvas, anchors, objectId: null, drawAnchors: true);

    // Snap-ring close indicator around first anchor when hovering to close.
    if (hoveringBezierClose && anchors.length >= 2) {
      final firstPx = viewport.designMmToScreen(
        anchors.first.position.x,
        anchors.first.position.y,
      );
      canvas.drawCircle(
        firstPx,
        10.0,
        Paint()
          ..color = const Color(0x3314B8A6)
          ..style = PaintingStyle.fill,
      );
      canvas.drawCircle(
        firstPx,
        10.0,
        Paint()
          ..color = const Color(0xFF0D9488)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  void _paintDrawDraft(Canvas canvas) {
    final screenPts = draftPoints
        .map((p) => viewport.designMmToScreen(p.x, p.y))
        .toList(growable: false);

    final strokePaint = Paint()
      ..color = const Color(0xFF0D9488)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    // Translucent ribbon preview for Satin Column draft.
    if (activeDrawTool == StudioTool.drawSatin && screenPts.length >= 2) {
      final path = Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
      for (var i = 1; i < screenPts.length; i++) {
        path.lineTo(screenPts[i].dx, screenPts[i].dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = drawColor.withValues(alpha: 0.28)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(3.0, drawSatinWidthMm * viewport.pxPerMm)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Translucent fill preview for Tatami Fill draft.
    if (activeDrawTool == StudioTool.drawTatami && screenPts.length >= 3) {
      final path = Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
      for (var i = 1; i < screenPts.length; i++) {
        path.lineTo(screenPts[i].dx, screenPts[i].dy);
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..color = drawColor.withValues(alpha: 0.26)
          ..style = PaintingStyle.fill,
      );
      canvas.drawPath(path, strokePaint);
    } else if (screenPts.length >= 2) {
      final path = Path()..moveTo(screenPts.first.dx, screenPts.first.dy);
      for (var i = 1; i < screenPts.length; i++) {
        path.lineTo(screenPts[i].dx, screenPts[i].dy);
      }
      canvas.drawPath(path, strokePaint);
    }

    // Rubber-band dashed line to live hover coordinate.
    if (drawHoverDesignMm != null) {
      final hoverScreen = viewport.designMmToScreen(
        drawHoverDesignMm!.dx,
        drawHoverDesignMm!.dy,
      );
      final rubberPaint = Paint()
        ..color = const Color(0xAA0D9488)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4;
      _drawDashedScreenLine(canvas, screenPts.last, hoverScreen, rubberPaint);
      if (activeDrawTool == StudioTool.drawTatami && screenPts.length >= 2) {
        _drawDashedScreenLine(
          canvas,
          hoverScreen,
          screenPts.first,
          rubberPaint,
        );
      }
    }

    // Vertex dots (highlight first point when snap-closing is available).
    final snapCloseAvailable = draftPoints.length >= 3 &&
        (activeDrawTool == StudioTool.drawTatami ||
            activeDrawTool == StudioTool.drawRunning);
    for (var i = 0; i < screenPts.length; i++) {
      final isSnap = i == 0 && snapCloseAvailable;
      final r = isSnap ? 5.5 : 3.5;
      canvas.drawCircle(
        screenPts[i],
        r,
        Paint()..color = isSnap ? const Color(0xFF14B8A6) : Colors.white,
      );
      canvas.drawCircle(
        screenPts[i],
        r,
        Paint()
          ..color = const Color(0xFF0F766E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  void _paintShapePreview(Canvas canvas) {
    final pts = shapePreviewPoints!;
    final path = Path();
    final first = viewport.designMmToScreen(pts.first.x, pts.first.y);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < pts.length; i++) {
      final p = viewport.designMmToScreen(pts[i].x, pts[i].y);
      path.lineTo(p.dx, p.dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = drawColor.withValues(alpha: 0.24)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF0D9488)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeJoin = StrokeJoin.round,
    );

    final b = shapePreviewBoundsMm!;
    final boxScreen = Rect.fromPoints(
      viewport.designMmToScreen(b.left, b.top),
      viewport.designMmToScreen(b.right, b.bottom),
    );
    final bp = Paint()
      ..color = const Color(0x880D9488)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    _drawDashedScreenLine(canvas, boxScreen.topLeft, boxScreen.topRight, bp);
    _drawDashedScreenLine(canvas, boxScreen.topRight, boxScreen.bottomRight, bp);
    _drawDashedScreenLine(
      canvas,
      boxScreen.bottomRight,
      boxScreen.bottomLeft,
      bp,
    );
    _drawDashedScreenLine(canvas, boxScreen.bottomLeft, boxScreen.topLeft, bp);

    final label = shapePreviewLabel;
    if (label != null && label.isNotEmpty) {
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final pillRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          boxScreen.right + 8,
          boxScreen.bottom + 8,
          tp.width + 12,
          tp.height + 6,
        ),
        const Radius.circular(5),
      );
      canvas.drawRRect(
        pillRect,
        Paint()..color = const Color(0xDD0F172A),
      );
      tp.paint(canvas, Offset(boxScreen.right + 14, boxScreen.bottom + 11));
    }
  }

  void _drawPolyline(
    Canvas canvas,
    List<Point2D> ring,
    Paint paint, {
    required bool closed,
  }) {
    if (ring.length < (closed ? 3 : 2)) return;
    final path = Path();
    final first = viewport.designMmToScreen(ring.first.x, ring.first.y);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < ring.length; i++) {
      final p = viewport.designMmToScreen(ring[i].x, ring[i].y);
      path.lineTo(p.dx, p.dy);
    }
    if (closed) {
      path.close();
    }
    canvas.drawPath(path, paint);
  }

  void _drawDashedScreenLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total < 1.0) return;
    const dash = 5.0;
    const gap = 3.0;
    final dir = (b - a) / total;
    var dist = 0.0;
    while (dist < total) {
      final end = math.min(total, dist + dash);
      canvas.drawLine(a + dir * dist, a + dir * end, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _StudioCanvasPainter oldDelegate) {
    final oldVp = oldDelegate.viewport;
    return oldVp.pxPerMm != viewport.pxPerMm ||
        oldVp.originScreen != viewport.originScreen ||
        oldVp.hoopWidthMm != viewport.hoopWidthMm ||
        oldVp.hoopHeightMm != viewport.hoopHeightMm ||
        oldVp.designCenterX != viewport.designCenterX ||
        oldVp.designCenterY != viewport.designCenterY ||
        oldVp.offsetXMm != viewport.offsetXMm ||
        oldVp.offsetYMm != viewport.offsetYMm ||
        !identical(oldDelegate.cachedStitchImage, cachedStitchImage) ||
        oldDelegate.cachedImageBoundsMm != cachedImageBoundsMm ||
        !listEquals(oldDelegate.visibleObjects, visibleObjects) ||
        !setEquals(oldDelegate.selectedIds, selectedIds) ||
        oldDelegate.hoopLabel != hoopLabel ||
        oldDelegate.hoopOverflow != hoopOverflow ||
        oldDelegate.lightFabric != lightFabric ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.gridSpacingMm != gridSpacingMm ||
        !listEquals(oldDelegate.smartGuides, smartGuides) ||
        oldDelegate.snapIndicatorDesignMm != snapIndicatorDesignMm ||
        oldDelegate.showHoop != showHoop ||
        oldDelegate.isVectorMode != isVectorMode ||
        oldDelegate.showVectors != showVectors ||
        oldDelegate.showNodes != showNodes ||
        oldDelegate.selectedNodeHandle != selectedNodeHandle ||
        oldDelegate.activeNodeHandle != activeNodeHandle ||
        oldDelegate.hoveredSegmentTarget != hoveredSegmentTarget ||
        oldDelegate.selectionBox != selectionBox ||
        oldDelegate.eraserCenter != eraserCenter ||
        oldDelegate.eraserRadiusPx != eraserRadiusPx ||
        oldDelegate.knifeStartDesignMm != knifeStartDesignMm ||
        oldDelegate.knifeCurrentDesignMm != knifeCurrentDesignMm ||
        !listEquals(oldDelegate.pencilStrokeDesignMm, pencilStrokeDesignMm) ||
        oldDelegate.pencilNearClose != pencilNearClose ||
        !listEquals(
          oldDelegate.pathEraserStrokeDesignMm,
          pathEraserStrokeDesignMm,
        ) ||
        oldDelegate.pathEraserHoverLocal != pathEraserHoverLocal ||
        oldDelegate.pathEraserRadiusMm != pathEraserRadiusMm ||
        oldDelegate.activeDrawTool != activeDrawTool ||
        !listEquals(oldDelegate.draftPoints, draftPoints) ||
        !listEquals(oldDelegate.bezierDraftAnchors, bezierDraftAnchors) ||
        oldDelegate.hoveringBezierClose != hoveringBezierClose ||
        !mapEquals(oldDelegate.selectedBezierPaths, selectedBezierPaths) ||
        oldDelegate.drawHoverDesignMm != drawHoverDesignMm ||
        oldDelegate.drawColor != drawColor ||
        oldDelegate.drawSatinWidthMm != drawSatinWidthMm ||
        !listEquals(oldDelegate.shapePreviewPoints, shapePreviewPoints) ||
        oldDelegate.shapePreviewBoundsMm != shapePreviewBoundsMm ||
        oldDelegate.shapePreviewLabel != shapePreviewLabel ||
        oldDelegate.simulatorVisible != simulatorVisible ||
        oldDelegate.simulatorTimeline != simulatorTimeline ||
        oldDelegate.simulatorStitchNotifier != simulatorStitchNotifier ||
        oldDelegate.trueView != trueView ||
        oldDelegate.showJumps != showJumps ||
        oldDelegate.showNeedleDrops != showNeedleDrops ||
        oldDelegate.angleGizmo?.angleDeg != angleGizmo?.angleDeg ||
        oldDelegate.angleGizmo?.pA != angleGizmo?.pA ||
        oldDelegate.draggingAngleGizmo != draggingAngleGizmo ||
        oldDelegate.selectionHandles?.rect != selectionHandles?.rect ||
        oldDelegate.activeSelectionHandle != activeSelectionHandle ||
        oldDelegate.selectionHandlePreviewLabel != selectionHandlePreviewLabel;
  }
}

/// Modal composer dialog opened when placing lettering with the Text tool (`T`).
class _TextComposerDialog extends StatefulWidget {
  const _TextComposerDialog({
    required this.initialOrigin,
    required this.strings,
  });

  final Point2D initialOrigin;
  final AppStrings strings;

  @override
  State<_TextComposerDialog> createState() => _TextComposerDialogState();
}

class _TextComposerDialogState extends State<_TextComposerDialog> {
  final TextEditingController _textCtrl = TextEditingController(text: 'STUDIO');
  TextFontStyle _fontStyle = TextFontStyle.blockBold;
  double _fontSizeMm = 12.0;
  double _letterSpacingMm = 0.8;
  TextAlignment _alignment = TextAlignment.center;
  double _arcAngleDeg = 0.0;
  double _arcRadiusMm = 40.0;

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _textCtrl.text;
    if (text.trim().isEmpty) return;
    Navigator.of(context).pop(
      StudioTextMeta(
        text: text,
        fontStyle: _fontStyle,
        fontSizeMm: _fontSizeMm,
        letterSpacingMm: _letterSpacingMm,
        alignment: _alignment,
        arcAngleDeg: _arcAngleDeg,
        arcRadiusMm: _arcRadiusMm,
        originX: widget.initialOrigin.x,
        originY: widget.initialOrigin.y,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final cs = Theme.of(context).colorScheme;

    return AlertDialog(
      key: const ValueKey('text_composer_dialog'),
      title: Row(
        children: [
          Icon(Icons.text_fields_rounded, color: cs.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(s.textComposerTitle)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('text_composer_input'),
                controller: _textCtrl,
                autofocus: true,
                maxLines: 3,
                minLines: 1,
                decoration: InputDecoration(
                  labelText: s.textInputLabel,
                  hintText: s.textInputHint,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              Text(
                s.textFontStyleLabel,
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              SegmentedButton<TextFontStyle>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: TextFontStyle.blockSans,
                    label: Text(s.textFontBlockSans, style: const TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: TextFontStyle.blockBold,
                    label: Text(s.textFontBlockBold, style: const TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: TextFontStyle.serif,
                    label: Text(s.textFontSerif, style: const TextStyle(fontSize: 11)),
                  ),
                ],
                selected: {_fontStyle},
                onSelectionChanged: (set) =>
                    setState(() => _fontStyle = set.first),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.textSizeMmLabel, style: const TextStyle(fontSize: 11.5)),
                  Text(
                    '${_fontSizeMm.toStringAsFixed(1)} mm',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _fontSizeMm,
                min: 4.0,
                max: 60.0,
                divisions: 56,
                onChanged: (v) => setState(() => _fontSizeMm = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.textLetterSpacingLabel, style: const TextStyle(fontSize: 11.5)),
                  Text(
                    '${_letterSpacingMm.toStringAsFixed(1)} mm',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _letterSpacingMm,
                min: -1.0,
                max: 10.0,
                divisions: 44,
                onChanged: (v) => setState(() => _letterSpacingMm = v),
              ),
              SegmentedButton<TextAlignment>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: TextAlignment.left,
                    label: Text(s.textAlignLeft, style: const TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: TextAlignment.center,
                    label: Text(s.textAlignCenter, style: const TextStyle(fontSize: 11)),
                  ),
                  ButtonSegment(
                    value: TextAlignment.right,
                    label: Text(s.textAlignRight, style: const TextStyle(fontSize: 11)),
                  ),
                ],
                selected: {_alignment},
                onSelectionChanged: (set) =>
                    setState(() => _alignment = set.first),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(s.textArcAngleLabel, style: const TextStyle(fontSize: 11.5)),
                  Text(
                    '${_arcAngleDeg.round()}°',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _arcAngleDeg,
                min: -180.0,
                max: 180.0,
                divisions: 72,
                onChanged: (v) => setState(() => _arcAngleDeg = v),
              ),
              if (_arcAngleDeg.abs() >= 0.5) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(s.textArcRadiusLabel, style: const TextStyle(fontSize: 11.5)),
                    Text(
                      '${_arcRadiusMm.round()} mm',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: _arcRadiusMm,
                  min: 12.0,
                  max: 150.0,
                  divisions: 69,
                  onChanged: (v) => setState(() => _arcRadiusMm = v),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('text_composer_submit'),
          onPressed: _submit,
          child: Text(s.textInsertConfirm),
        ),
      ],
    );
  }
}

/// Interactive floating Navigator Minimap overlay showing hoop outline,
/// scaled object silhouettes, and draggable viewport rectangle.
class _NavigatorMinimapCard extends StatelessWidget {
  const _NavigatorMinimapCard({
    required this.controller,
    required this.canvasController,
    required this.viewport,
    required this.plotSize,
    required this.onClose,
  });

  final StudioController controller;
  final StudioCanvasController canvasController;
  final _StudioViewport viewport;
  final Size plotSize;
  final VoidCallback onClose;

  static const double _mapW = 144.0;
  static const double _mapH = 104.0;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hw = math.max(10.0, controller.machinePreset.hoopWidthMm);
    final hh = math.max(10.0, controller.machinePreset.hoopHeightMm);
    final scale = math.min((_mapW - 16) / (hw * 1.4), (_mapH - 16) / (hh * 1.4));

    void panToLocal(Offset localPos) {
      final targetHoopX = (localPos.dx - _mapW * 0.5) / math.max(0.01, scale);
      final targetHoopY = (localPos.dy - _mapH * 0.5) / math.max(0.01, scale);
      final nextPan = Offset(
        -targetHoopX * viewport.pxPerMm,
        -targetHoopY * viewport.pxPerMm,
      );
      canvasController.panBy(nextPan - canvasController.panPx);
    }

    return Material(
      key: const ValueKey('navigator_minimap_card'),
      elevation: 4,
      color: cs.surface.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: _mapW + 2,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: cs.outlineVariant),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              height: 22,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(7),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${(canvasController.zoom * 100).round()}%',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: onClose,
                    child: Icon(
                      Icons.close_rounded,
                      size: 13,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => panToLocal(d.localPosition),
              onPanUpdate: (d) => panToLocal(d.localPosition),
              child: CustomPaint(
                size: const Size(_mapW, _mapH),
                painter: _MinimapPainter(
                  viewport: viewport,
                  plotSize: plotSize,
                  objects: controller.visibleTransformedObjects,
                  hoopWidthMm: hw,
                  hoopHeightMm: hh,
                  mapScale: scale,
                  accentColor: cs.primary,
                  outlineColor: cs.outline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MinimapPainter extends CustomPainter {
  const _MinimapPainter({
    required this.viewport,
    required this.plotSize,
    required this.objects,
    required this.hoopWidthMm,
    required this.hoopHeightMm,
    required this.mapScale,
    required this.accentColor,
    required this.outlineColor,
  });

  final _StudioViewport viewport;
  final Size plotSize;
  final List<StudioObject> objects;
  final double hoopWidthMm;
  final double hoopHeightMm;
  final double mapScale;
  final Color accentColor;
  final Color outlineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;

    final hoopRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: hoopWidthMm * mapScale,
      height: hoopHeightMm * mapScale,
    );
    canvas.drawRect(
      hoopRect,
      Paint()
        ..color = outlineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    for (final obj in objects) {
      final p = Paint()
        ..color = Color.fromARGB(200, obj.colorR, obj.colorG, obj.colorB)
        ..style = PaintingStyle.fill;
      for (final poly in obj.polygons) {
        if (poly.outer.length < 3 || isOpenPolygon(poly)) continue;
        final path = Path();
        for (var i = 0; i < poly.outer.length; i++) {
          final hx = poly.outer[i].x -
              viewport.designCenterX +
              viewport.offsetXMm;
          final hy = poly.outer[i].y -
              viewport.designCenterY +
              viewport.offsetYMm;
          final sx = cx + hx * mapScale;
          final sy = cy + hy * mapScale;
          if (i == 0) {
            path.moveTo(sx, sy);
          } else {
            path.lineTo(sx, sy);
          }
        }
        path.close();
        canvas.drawPath(path, p);
      }
    }

    // Active viewport box
    final tlMm = viewport.screenToHoopMm(Offset.zero);
    final brMm = viewport.screenToHoopMm(
      Offset(plotSize.width, plotSize.height),
    );
    final viewRect = Rect.fromLTRB(
      cx + tlMm.dx * mapScale,
      cy + tlMm.dy * mapScale,
      cx + brMm.dx * mapScale,
      cy + brMm.dy * mapScale,
    );
    canvas.drawRect(
      viewRect,
      Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _MinimapPainter old) => true;
}
