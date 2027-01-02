import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../exporters/brother_palette.dart';
import '../exporters/production_worksheet.dart';
import '../exporters/thread_charts.dart';
import '../l10n/app_strings.dart';
import '../models/machine_preset.dart';
import '../src/rust/geom/boolean.dart';
import '../src/rust/model/element.dart';
import '../src/rust/model/geometry.dart';
import '../src/rust/model/stitch_plan.dart';
import '../src/rust/trace/vtracer_engine.dart';
import 'bezier_path.dart';
import 'fabric_presets.dart';
import 'png_exporter.dart';
import 'recent_projects.dart';
import 'snap_engine.dart';
import 'studio_engine.dart';
import 'studio_models.dart';
import 'svg_appearance_exporter.dart';
import 'swatch_library.dart';
import 'text_lettering.dart';
import 'ttf_outline_parser.dart';

class _StudioSnapshot {
  const _StudioSnapshot({
    required this.items,
    required this.selectedObjectIds,
    required this.baseWidthMm,
    required this.baseHeightMm,
    required this.baseCenterX,
    required this.baseCenterY,
    required this.targetWidthMm,
    required this.targetHeightMm,
    required this.rotationDeg,
    required this.offsetXMm,
    required this.offsetYMm,
    required this.designLabel,
    required this.revision,
    required this.activeThreadBrand,
    required this.activeFabricPresetId,
    required this.colorways,
    required this.activeColorwayId,
    required this.documentSwatches,
    required this.layers,
    required this.artboards,
    required this.activeArtboardId,
    required this.guides,
  });

  final List<StudioItem> items;
  final Set<String> selectedObjectIds;
  final double baseWidthMm;
  final double baseHeightMm;
  final double baseCenterX;
  final double baseCenterY;
  final double targetWidthMm;
  final double targetHeightMm;
  final double rotationDeg;
  final double offsetXMm;
  final double offsetYMm;
  final String designLabel;
  final int revision;
  final ThreadBrand activeThreadBrand;
  final FabricPresetId? activeFabricPresetId;
  final List<StudioColorway> colorways;
  final String? activeColorwayId;
  final List<DocumentSwatch> documentSwatches;
  final List<StudioLayer> layers;
  final List<StudioArtboard> artboards;
  final String? activeArtboardId;
  final List<RulerGuide> guides;
}

/// Central state controller for the docked Wilcom/Inkscape-style Studio.
///
/// Orchestrates `open_stitch_core` calls (`traceImage`, `importSvg`,
/// `generateStitches`, `autorouteObjectOrder`, `exportPes`), Undo/Redo history,
/// selection, view toggles, physical transforms, and machine constraints.
class StudioController extends ChangeNotifier {
  StudioController({
    StudioEngine? engine,
    MachinePreset initialMachinePreset = MachinePresets.defaultPreset,
  })  : engine = engine ?? const RustStudioEngine(),
        _machinePreset = initialMachinePreset,
        _targetWidthMm = initialMachinePreset.safeDefaultTargetWidthMm,
        _targetHeightMm = initialMachinePreset.safeDefaultTargetWidthMm,
        _traceConfig = defaultTraceConfig(
          targetWidthMm: initialMachinePreset.safeDefaultTargetWidthMm,
        ) {
    StudioClipboard.instance.addListener(_safeNotify);
  }

  final StudioEngine engine;

  static const int _maxHistory = 40;
  static const Duration _regenDebounce = Duration(milliseconds: 80);
  static int _projectIdSeq = 0;

  MachinePreset _machinePreset;

  // Source asset metadata (for re-tracing with updated vtracer params).
  String _projectId = 'proj_${++_projectIdSeq}';
  Uint8List? _sourceImageBytes;
  String? _sourceSvgText;
  String? _sourceFileName;
  String? _projectFilePath;
  bool _isSvgSource = false;
  int _sourceWidthPx = 0;
  int _sourceHeightPx = 0;

  // Revision-based dirty tracking (0 = clean blank/loaded).
  int _revisionSeq = 0;
  int _currentRevision = 0;
  int _savedRevision = 0;

  // Tracing configuration.
  TraceConfig _traceConfig;

  // Document objects & generated stitch plan.
  List<StudioItem> _items = const [];
  List<StudioObject> _transformedActiveObjects = const [];
  Bounds2D _activeBounds =
      const Bounds2D(minX: 0, minY: 0, maxX: 0, maxY: 0);
  StitchPlan? _stitchPlan;
  Map<String, int> _objectStitchCounts = const {};

  // Transform & metadata.
  String _designLabel = 'OPEN_STITCH';
  double _baseWidthMm = 0.0;
  double _baseHeightMm = 0.0;
  double _baseCenterX = 0.0;
  double _baseCenterY = 0.0;
  double _targetWidthMm;
  double _targetHeightMm;
  bool _lockAspectRatio = true;
  double _rotationDeg = 0.0;
  double _offsetXMm = 0.0;
  double _offsetYMm = 0.0;
  bool _isDraggingOffset = false;

  // Workspace dual-mode & tool/selection state.
  StudioWorkspaceMode _workspaceMode = StudioWorkspaceMode.stitch;
  StudioTool _activeTool = StudioTool.select;
  Set<String> _selectedObjectIds = const {};

  // Manual drawing draft (`R`, `S`, `F`), Bézier draft (`B`), & vector shape primitive options.
  List<Point2D> _draftPoints = const [];
  List<BezierAnchor> _bezierDraftAnchors = const [];
  int _manualIdCounter = 0;
  int _groupCounter = 0;
  BrotherThreadColor? _customDrawColor;
  SampledStyle? _sampledStyle;
  int _polygonSides = 5;
  bool _polygonStarMode = false;
  double _starInnerRatio = 0.45;
  double _pencilSmoothMm = 0.35;
  double _pathEraserRadiusMm = 2.0;
  double _rectCornerRadiusMm = 0.0;
  double _arcSweepDeg = 270.0;
  bool _arcClosedPie = false;
  double _spiralTurns = 3.0;
  final Map<String, TtfFontParser> _customFonts = {};
  bool _segmentUndoPushed = false;

  // Phase 9 (v0.9.0): Thread brand charts, Fabric presets & Colorways
  ThreadBrand _activeThreadBrand = ThreadBrand.brother;
  FabricPresetId? _activeFabricPresetId;
  List<StudioColorway> _colorways = const [];
  String? _activeColorwayId;
  int _colorwayCounter = 0;
  List<DocumentSwatch> _documentSwatches = const [];
  int _swatchCounter = 0;
  int _appearanceCounter = 0;
  List<StudioLayer> _layers = const [];
  int _layerCounter = 0;
  String? _isolatedGroupId;
  String? _isolatedLayerId;
  List<StudioArtboard> _artboards = const [];
  String? _activeArtboardId;
  int _artboardCounter = 0;
  List<RulerGuide> _guides = const [];
  bool _guidesLocked = false;
  int _guideCounter = 0;
  bool _snapToSegments = false;
  bool _wireframeMode = false;
  bool _showNavigatorMinimap = false;
  bool _angleUndoPushed = false;

  // Live node-edit drag & selection state (`N`).
  bool _isDraggingNode = false;
  NodeHandleRef? _selectedNodeHandle;

  // Slow Redraw / Stitch-Out Simulator state.
  bool _simulatorVisible = false;
  bool _simulatorPlaying = false;
  double _simulatorSpeed = 10.0;
  SimulatorTimeline _simulatorTimeline = SimulatorTimeline.empty;
  final ValueNotifier<int> simulatorStitchNotifier = ValueNotifier<int>(0);

  // View toggles.
  bool _lightFabric = true;
  bool _trueView = true;
  bool _showVectors = false;
  bool _showNeedleDrops = false;
  bool _showJumps = false;
  bool _showGrid = true;
  bool _showRulers = true;
  bool _showHoop = true;
  bool _snapToGrid = false;
  bool _snapToPoints = false;
  double _gridSpacingMm = 5.0;
  bool _smartGuidesEnabled = true;
  bool _isTranslatingObjects = false;
  Point2D? _translateDragOriginCenterHoopMm;
  double _translateAccumBaseDx = 0.0;
  double _translateAccumBaseDy = 0.0;
  LastTransformRecord? _lastTransform;
  bool _isTransformingSelection = false;
  List<StudioItem>? _transformDragStartItems;
  Point2D? _transformDragPivotBase;

  // Status & concurrency control.
  bool _isBusy = false;
  String? _lastError;
  int _genNonce = 0;
  Timer? _debounceTimer;
  bool _disposed = false;

  // Undo / Redo history.
  final List<_StudioSnapshot> _undoStack = [];
  final List<_StudioSnapshot> _redoStack = [];

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  MachinePreset get machinePreset => _machinePreset;
  String get projectId => _projectId;
  Uint8List? get sourceImageBytes => _sourceImageBytes;
  String? get sourceSvgText => _sourceSvgText;
  String? get sourceFileName => _sourceFileName;
  String? get projectFilePath => _projectFilePath;
  bool get isDirty => _currentRevision != _savedRevision;
  int get changeRevision => _currentRevision;
  bool get isSvgSource => _isSvgSource;
  bool get hasRasterSource => _sourceImageBytes != null && !_isSvgSource;
  int get sourceWidthPx => _sourceWidthPx;
  int get sourceHeightPx => _sourceHeightPx;

  TraceConfig get traceConfig => _traceConfig;

  List<StudioItem> get allItems => List.unmodifiable(_items);

  List<StudioItem> get activeItems =>
      _items.where((i) => !i.excluded).toList(growable: false);

  List<StudioItem> get excludedItems =>
      _items.where((i) => i.excluded).toList(growable: false);

  int get excludedCount => _items.where((i) => i.excluded).length;

  List<StudioObject> get transformedActiveObjects =>
      _transformedActiveObjects;

  List<StudioObject> get visibleTransformedObjects => _items
      .where(isItemEffectivelyVisible)
      .map((i) {
        final idx = _transformedActiveObjects.indexWhere((o) => o.id == i.id);
        return idx >= 0 ? _transformedActiveObjects[idx] : i.baseObject;
      })
      .toList(growable: false);

  Bounds2D get activeBounds => _activeBounds;
  double get _activeBoundsWidth => _activeBounds.maxX - _activeBounds.minX;
  double get _activeBoundsHeight => _activeBounds.maxY - _activeBounds.minY;

  StitchPlan? get stitchPlan => _stitchPlan;

  int stitchCountFor(String objectId) => _objectStitchCounts[objectId] ?? 0;

  String get designLabel => _designLabel;
  double get baseWidthMm => _baseWidthMm;
  double get baseHeightMm => _baseHeightMm;
  double get targetWidthMm => _targetWidthMm;
  double get targetHeightMm => _targetHeightMm;
  bool get lockAspectRatio => _lockAspectRatio;
  double get rotationDeg => _rotationDeg;
  double get offsetXMm => _offsetXMm;
  double get offsetYMm => _offsetYMm;

  /// Effective rendered width in mm (from stitch plan when present).
  double get effectiveWidthMm {
    final plan = _stitchPlan;
    if (plan != null && plan.widthMm > 0) return plan.widthMm;
    return _activeBoundsWidth > 0 ? _activeBoundsWidth : 0.0;
  }

  /// Effective rendered height in mm (from stitch plan when present).
  double get effectiveHeightMm {
    final plan = _stitchPlan;
    if (plan != null && plan.heightMm > 0) return plan.heightMm;
    return _activeBoundsHeight > 0 ? _activeBoundsHeight : 0.0;
  }

  bool get exceedsHoop {
    final plan = _stitchPlan;
    final w = plan != null && plan.widthMm > 0 ? plan.widthMm : _activeBoundsWidth;
    final h = plan != null && plan.heightMm > 0 ? plan.heightMm : _activeBoundsHeight;
    if (w <= 0 && h <= 0) return false;
    final halfW = w * 0.5 + _offsetXMm.abs();
    final halfH = h * 0.5 + _offsetYMm.abs();
    return (plan?.exceedsHoop ?? false) ||
        halfW > _machinePreset.hoopWidthMm * 0.5 + 0.05 ||
        halfH > _machinePreset.hoopHeightMm * 0.5 + 0.05;
  }

  StudioWorkspaceMode get workspaceMode => _workspaceMode;
  StudioTool get activeTool => _activeTool;
  ThreadBrand get activeThreadBrand => _activeThreadBrand;
  FabricPresetId? get activeFabricPresetId => _activeFabricPresetId;
  List<StudioColorway> get colorways => List.unmodifiable(_colorways);
  String? get activeColorwayId => _activeColorwayId;
  List<DocumentSwatch> get documentSwatches =>
      List.unmodifiable(_documentSwatches);
  List<StudioLayer> get layers => List.unmodifiable(_layers);
  String? get isolatedGroupId => _isolatedGroupId;
  String? get isolatedLayerId => _isolatedLayerId;
  bool get isInIsolationMode =>
      _isolatedGroupId != null || _isolatedLayerId != null;
  String? get isolationLabel {
    if (_isolatedGroupId != null) return _isolatedGroupId;
    if (_isolatedLayerId != null) {
      for (final l in _layers) {
        if (l.id == _isolatedLayerId) return l.name;
      }
      return _isolatedLayerId;
    }
    return null;
  }

  List<StudioArtboard> get artboards => List.unmodifiable(_artboards);
  String? get activeArtboardId => _activeArtboardId;
  StudioArtboard? get activeArtboard {
    if (_activeArtboardId == null) return null;
    for (final ab in _artboards) {
      if (ab.id == _activeArtboardId) return ab;
    }
    return _artboards.isEmpty ? null : _artboards.first;
  }

  List<RulerGuide> get guides => List.unmodifiable(_guides);
  bool get guidesLocked => _guidesLocked;
  bool get snapToSegments => _snapToSegments;
  bool get wireframeMode => _wireframeMode;
  bool get showNavigatorMinimap => _showNavigatorMinimap;
  Set<String> get selectedObjectIds => Set.unmodifiable(_selectedObjectIds);
  Set<String> get lockedObjectIds => _items
      .where((i) => !i.excluded && i.locked)
      .map((i) => i.id)
      .toSet();
  NodeHandleRef? get selectedNodeHandle => _selectedNodeHandle;
  bool get canUngroupSelection => selectedItems.any((i) => i.groupId != null);

  bool get isDrawingTool =>
      _activeTool == StudioTool.drawRunning ||
      _activeTool == StudioTool.drawSatin ||
      _activeTool == StudioTool.drawTatami;

  bool get isVectorShapeTool =>
      _activeTool == StudioTool.drawRect ||
      _activeTool == StudioTool.drawEllipse ||
      _activeTool == StudioTool.drawPolygon ||
      _activeTool == StudioTool.drawLine ||
      _activeTool == StudioTool.drawArc ||
      _activeTool == StudioTool.drawSpiral;

  bool get isBezierTool => _activeTool == StudioTool.drawBezier;

  List<BezierAnchor> get bezierDraftAnchors =>
      List.unmodifiable(_bezierDraftAnchors);

  bool get isBezierDraft => _bezierDraftAnchors.isNotEmpty;

  bool get canFinishBezierOpen => isBezierTool && _bezierDraftAnchors.length >= 2;

  bool get canCloseBezier =>
      isBezierTool &&
      (_bezierDraftAnchors.length >= 3 ||
          (_bezierDraftAnchors.length == 2 &&
              _bezierDraftAnchors.any(
                (a) => a.inHandle != null || a.outHandle != null,
              )));

  /// Returns the transformed cubic Bézier curve metadata for [objectId] in
  /// design-mm coordinates, or `null` if the object is not a Bézier shape.
  StudioBezierPath? transformedBezierPathFor(String objectId) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0) return null;
    final bp = _items[idx].bezierPath;
    if (bp == null) return null;
    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    return transformBezierPath(
      bp,
      centerX: _baseCenterX,
      centerY: _baseCenterY,
      scaleX: sx,
      scaleY: sy,
      rotationDeg: _rotationDeg,
    );
  }

  /// Returns the currently selected Bézier anchor node mode, if any.
  BezierNodeMode? get selectedBezierNodeMode {
    final ref = _selectedNodeHandle;
    if (ref == null) return null;
    if (ref.target != NodeHandleTarget.bezierAnchor &&
        ref.target != NodeHandleTarget.bezierInHandle &&
        ref.target != NodeHandleTarget.bezierOutHandle) {
      return null;
    }
    final idx = _items.indexWhere((i) => i.id == ref.objectId && !i.excluded);
    if (idx < 0) return null;
    final bp = _items[idx].bezierPath;
    if (bp == null || ref.pointIndex < 0 || ref.pointIndex >= bp.anchors.length) {
      return null;
    }
    return bp.anchors[ref.pointIndex].mode;
  }

  int get polygonSides => _polygonSides;
  bool get polygonStarMode => _polygonStarMode;
  double get starInnerRatio => _starInnerRatio;
  double get pencilSmoothMm => _pencilSmoothMm;
  double get pathEraserRadiusMm => _pathEraserRadiusMm;
  double get rectCornerRadiusMm => _rectCornerRadiusMm;
  double get arcSweepDeg => _arcSweepDeg;
  bool get arcClosedPie => _arcClosedPie;
  double get spiralTurns => _spiralTurns;
  List<String> get loadedCustomFontNames =>
      List.unmodifiable(_customFonts.keys.toList()..sort());

  void setArcSweepDeg(double deg) {
    final next = deg.clamp(15.0, 355.0);
    if ((_arcSweepDeg - next).abs() < 1e-3) return;
    _arcSweepDeg = next;
    _safeNotify();
  }

  void setArcClosedPie(bool closed) {
    if (_arcClosedPie == closed) return;
    _arcClosedPie = closed;
    _safeNotify();
  }

  void setSpiralTurns(double turns) {
    final next = turns.clamp(1.0, 10.0);
    if ((_spiralTurns - next).abs() < 1e-3) return;
    _spiralTurns = next;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Group 3 — Direct Segment Drag, Arc/Spiral, Text-on-Path, TTF Fonts &
  // Compound Paths
  // ---------------------------------------------------------------------------

  void beginSegmentDrag() {
    _segmentUndoPushed = false;
  }

  void dragBezierSegment(
    String objectId, {
    required int segmentIndex,
    required double t,
    required double dxDesignMm,
    required double dyDesignMm,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final bp = _items[idx].bezierPath;
    if (bp == null) return;
    if (!_segmentUndoPushed) {
      _pushUndo();
      _segmentUndoPushed = true;
    }
    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final rad = -_rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final dxBase = (dxDesignMm * cosA - dyDesignMm * sinA) / (sx.abs() < 1e-6 ? 1.0 : sx);
    final dyBase = (dxDesignMm * sinA + dyDesignMm * cosA) / (sy.abs() < 1e-6 ? 1.0 : sy);

    final nextBp = dragBezierCurveSegment(
      bp,
      segmentIndex: segmentIndex,
      t: t,
      dx: dxBase,
      dy: dyBase,
    );
    final flat = flattenBezierPath(nextBp);
    final poly = Polygon2D(
      outer: flat,
      holes: const [],
      areaMm2: nextBp.closed ? computeRingAreaMm2(flat) : -1.0,
    );
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = nextItems[idx].copyWith(
      baseObject: copyStudioObject(
        nextItems[idx].baseObject,
        polygons: [poly],
        satinRails: null,
      ),
      bezierPath: nextBp,
    );
    _items = nextItems;
    _rebuildTransformedObjects();
    _safeNotify();
  }

  void endSegmentDrag() {
    if (!_segmentUndoPushed) return;
    _segmentUndoPushed = false;
    _scheduleRegenerate(immediate: true);
  }

  Point2D _designToBase(Point2D p) {
    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    return inverseTransformPoint(
      p,
      centerX: _baseCenterX,
      centerY: _baseCenterY,
      scaleX: sx,
      scaleY: sy,
      rotationDeg: _rotationDeg,
    );
  }

  Future<String?> commitArcPrimitive(
    double x0DesignMm,
    double y0DesignMm,
    double x1DesignMm,
    double y1DesignMm,
  ) async {
    final p0 = _designToBase(Point2D(x: x0DesignMm, y: y0DesignMm));
    final p1 = _designToBase(Point2D(x: x1DesignMm, y: y1DesignMm));
    final pts = buildArcPolyline(
      p0.x,
      p0.y,
      p1.x,
      p1.y,
      sweepAngleDeg: _arcSweepDeg,
      closedPie: _arcClosedPie,
    );
    if (pts.length < 2) return null;
    final poly = Polygon2D(
      outer: pts,
      holes: const [],
      areaMm2: _arcClosedPie ? computeRingAreaMm2(pts) : -1.0,
    );
    final color = activeDrawColor;
    final id = 'manual_${++_manualIdCounter}';
    final defaults = copyStitchParams(
      defaultStitchParams(),
      maxStitchLengthMm: math.min(3.0, _machinePreset.maxStitchLengthMm),
    );
    final obj = StudioObject(
      id: id,
      brotherIndex: color.index,
      brotherName: color.name,
      colorR: color.r,
      colorG: color.g,
      colorB: color.b,
      visible: true,
      isDarkOutline: false,
      stitchType:
          _arcClosedPie ? StitchType.tatamiFill : StitchType.runningStitch,
      polygons: [poly],
      params: defaults,
      hasFill: _arcClosedPie,
      strokeColorIndex: color.index,
      strokeWidthMm: 0.6,
    );
    _pushUndo();
    _items = [
      ..._items,
      StudioItem(
        baseObject: obj,
        hasFill: _arcClosedPie,
        strokeColorIndex: color.index,
        strokeWidthMm: 0.6,
      ),
    ];
    _selectedObjectIds = {id};
    _rebuildTransformedObjects();
    _safeNotify();
    await regenerateStitches(immediate: true);
    return id;
  }

  Future<String?> commitSpiralPrimitive(
    double x0DesignMm,
    double y0DesignMm,
    double x1DesignMm,
    double y1DesignMm,
  ) async {
    final p0 = _designToBase(Point2D(x: x0DesignMm, y: y0DesignMm));
    final p1 = _designToBase(Point2D(x: x1DesignMm, y: y1DesignMm));
    final pts = buildSpiralPolyline(
      p0.x,
      p0.y,
      p1.x,
      p1.y,
      turns: _spiralTurns,
    );
    if (pts.length < 2) return null;
    final poly = Polygon2D(
      outer: pts,
      holes: const [],
      areaMm2: -1.0,
    );
    final color = activeDrawColor;
    final id = 'manual_${++_manualIdCounter}';
    final defaults = copyStitchParams(
      defaultStitchParams(),
      maxStitchLengthMm: math.min(3.0, _machinePreset.maxStitchLengthMm),
    );
    final obj = StudioObject(
      id: id,
      brotherIndex: color.index,
      brotherName: color.name,
      colorR: color.r,
      colorG: color.g,
      colorB: color.b,
      visible: true,
      isDarkOutline: false,
      stitchType: StitchType.runningStitch,
      polygons: [poly],
      params: defaults,
      hasFill: false,
      strokeColorIndex: color.index,
      strokeWidthMm: 0.6,
    );
    _pushUndo();
    _items = [
      ..._items,
      StudioItem(
        baseObject: obj,
        hasFill: false,
        strokeColorIndex: color.index,
        strokeWidthMm: 0.6,
      ),
    ];
    _selectedObjectIds = {id};
    _rebuildTransformedObjects();
    _safeNotify();
    await regenerateStitches(immediate: true);
    return id;
  }

  /// Parses and registers a TrueType `.TTF` font in memory for text objects.
  bool loadCustomFontBytes(
    Uint8List bytes,
    String fontName, {
    String? path,
  }) {
    final parser = TtfFontParser.parse(bytes);
    if (parser == null) return false;
    final key = fontName.trim().isEmpty ? 'CustomFont' : fontName.trim();
    _customFonts[key] = parser;
    _safeNotify();
    return true;
  }

  Future<bool> attachTextToPath(String textItemId, String pathObjectId) async {
    final idx = _items.indexWhere((i) => i.id == textItemId && !i.excluded);
    if (idx < 0) return false;
    final meta = _items[idx].textMeta;
    if (meta == null) return false;
    if (!_items.any((i) => i.id == pathObjectId && !i.excluded)) return false;
    return updateObjectTextMeta(
      textItemId,
      meta.copyWith(pathObjectId: pathObjectId),
    );
  }

  Future<bool> detachTextFromPath(String textItemId) async {
    final idx = _items.indexWhere((i) => i.id == textItemId && !i.excluded);
    if (idx < 0) return false;
    final meta = _items[idx].textMeta;
    if (meta == null) return false;
    return updateObjectTextMeta(
      textItemId,
      meta.copyWith(pathObjectId: null),
    );
  }

  bool get canMakeCompoundPath =>
      selectedItems
          .where((i) => !i.locked && i.baseObject.polygons.isNotEmpty)
          .length >=
      2;

  bool get canReleaseCompoundPath => selectedItems.any(
        (i) => !i.locked && i.baseObject.polygons.length >= 2,
      );

  /// Combines 2+ selected objects into one multi-polygon compound path object.
  Future<bool> makeCompoundPath() async {
    final targets = selectedItems
        .where((i) => !i.locked && i.baseObject.polygons.isNotEmpty)
        .toList(growable: false);
    if (targets.length < 2) return false;
    _pushUndo();
    final combinedPolys = <Polygon2D>[
      for (final t in targets) ...t.baseObject.polygons,
    ];
    final first = targets.first;
    final targetIds = targets.map((t) => t.id).toSet();
    final merged = first.copyWith(
      baseObject: copyStudioObject(
        first.baseObject,
        polygons: combinedPolys,
        satinRails: null,
      ),
      bezierPath: null,
      rectMeta: null,
      textMeta: null,
    );
    _items = [
      for (final i in _items)
        if (i.id == first.id)
          merged
        else if (!targetIds.contains(i.id))
          i,
    ];
    _selectedObjectIds = {first.id};
    _rebuildTransformedObjects();
    _safeNotify();
    await regenerateStitches(immediate: true);
    return true;
  }

  /// Splits multi-polygon compound path objects back into independent items.
  Future<int> releaseCompoundPath() async {
    final targets = selectedItems
        .where((i) => !i.locked && i.baseObject.polygons.length >= 2)
        .toList(growable: false);
    if (targets.isEmpty) return 0;
    _pushUndo();
    final nextItems = <StudioItem>[];
    final newSelection = <String>{};
    var count = 0;
    for (final item in _items) {
      if (targets.any((t) => t.id == item.id)) {
        for (var pi = 0; pi < item.baseObject.polygons.length; pi++) {
          final poly = item.baseObject.polygons[pi];
          final nid = pi == 0 ? item.id : 'manual_${++_manualIdCounter}';
          nextItems.add(
            item.copyWith(
              baseObject: copyStudioObject(
                item.baseObject,
                id: nid,
                polygons: [poly],
                satinRails: null,
              ),
              bezierPath: null,
              rectMeta: null,
              textMeta: null,
            ),
          );
          newSelection.add(nid);
          count++;
        }
      } else {
        nextItems.add(item);
      }
    }
    _items = nextItems;
    _selectedObjectIds = newSelection;
    _rebuildTransformedObjects();
    _safeNotify();
    await regenerateStitches(immediate: true);
    return count;
  }

  void setRectCornerRadiusMm(double mm) {
    final next = mm.clamp(0.0, 50.0);
    if ((_rectCornerRadiusMm - next).abs() < 1e-4) return;
    _rectCornerRadiusMm = next;
    _safeNotify();
  }

  void setPencilSmoothMm(double mm) {
    final next = mm.clamp(0.05, 2.0);
    if ((_pencilSmoothMm - next).abs() < 1e-4) return;
    _pencilSmoothMm = next;
    _safeNotify();
  }

  void setPathEraserRadiusMm(double mm) {
    final next = mm.clamp(0.5, 10.0);
    if ((_pathEraserRadiusMm - next).abs() < 1e-4) return;
    _pathEraserRadiusMm = next;
    _safeNotify();
  }

  bool get canExpandStrokeSelection => selectedItems.any(
        (i) =>
            !i.locked &&
            i.baseObject.polygons.isNotEmpty &&
            (i.hasStroke || i.baseObject.polygons.any(isOpenPolygon)),
      );

  void setPolygonSides(int sides) {
    final next = sides.clamp(3, 12);
    if (_polygonSides == next) return;
    _polygonSides = next;
    _safeNotify();
  }

  void setPolygonStarMode(bool star) {
    if (_polygonStarMode == star) return;
    _polygonStarMode = star;
    _safeNotify();
  }

  void setStarInnerRatio(double ratio) {
    final next = ratio.clamp(0.20, 0.85);
    if ((_starInnerRatio - next).abs() < 1e-4) return;
    _starInnerRatio = next;
    _safeNotify();
  }

  List<Point2D> get draftPoints => List.unmodifiable(_draftPoints);
  bool get isDrawingDraft => _draftPoints.isNotEmpty;
  int get minPointsForActiveDrawTool =>
      _activeTool == StudioTool.drawTatami ? 3 : 2;
  bool get canFinishDraft =>
      isDrawingTool && _draftPoints.length >= minPointsForActiveDrawTool;

  BrotherThreadColor get activeDrawColor {
    if (_customDrawColor != null) return _customDrawColor!;
    return (_activeTool == StudioTool.drawTatami ||
            isVectorShapeTool ||
            isBezierTool)
        ? BrotherPalette.byIndex(58) // Harvest Gold
        : BrotherPalette.byIndex(20); // Black
  }

  SampledStyle? get sampledStyle => _sampledStyle;

  bool get canOffsetSelection => selectedItems.any(
        (i) => !i.locked && i.baseObject.polygons.isNotEmpty,
      );

  bool get simulatorVisible => _simulatorVisible;
  bool get simulatorPlaying => _simulatorPlaying;
  double get simulatorSpeed => _simulatorSpeed;
  SimulatorTimeline get simulatorTimeline => _simulatorTimeline;
  int get simulatorStitchIndex => simulatorStitchNotifier.value;

  StudioItem? get singleSelectedItem {
    if (_selectedObjectIds.length != 1) return null;
    final id = _selectedObjectIds.first;
    for (final item in _items) {
      if (item.id == id && !item.excluded) return item;
    }
    return null;
  }

  List<StudioItem> get selectedItems => _items
      .where((i) => !i.excluded && _selectedObjectIds.contains(i.id))
      .toList(growable: false);

  bool get lightFabric => _lightFabric;
  bool get trueView => _trueView;
  bool get showVectors => _showVectors;
  bool get showNeedleDrops => _showNeedleDrops;
  bool get showJumps => _showJumps;
  bool get showGrid => _showGrid;
  bool get showRulers => _showRulers;
  bool get showHoop => _showHoop;
  bool get snapToGrid => _snapToGrid;
  bool get snapToPoints => _snapToPoints;
  double get gridSpacingMm => _gridSpacingMm;
  bool get smartGuidesEnabled => _smartGuidesEnabled;
  Point2D? get translateDragOriginCenterHoopMm =>
      _translateDragOriginCenterHoopMm;
  bool get hasUnlockedSelection => selectedItems.any((i) => !i.locked);
  bool get canCopy => selectedItems.isNotEmpty;
  bool get canPaste => StudioClipboard.instance.isNotEmpty;
  bool get canTransformAgain => _lastTransform != null && hasUnlockedSelection;
  LastTransformRecord? get lastTransform => _lastTransform;
  bool get canDistributeSelection =>
      selectedItems.where((i) => !i.locked).length >= 3;

  bool get isBusy => _isBusy;
  String? get lastError => _lastError;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  bool get canExportStitches =>
      _stitchPlan != null && _stitchPlan!.totalStitches > 0;

  bool get canExportSvg => visibleTransformedObjects.isNotEmpty;

  bool get canExport => canExportStitches || canExportSvg;

  bool get canSaveProject => _items.isNotEmpty;

  bool get canRunBooleanOps {
    var closedCount = 0;
    for (final item in selectedItems) {
      if (item.locked) continue;
      if (item.baseObject.polygons.any((p) => !isOpenPolygon(p))) {
        closedCount++;
        if (closedCount >= 2) return true;
      }
    }
    return false;
  }

  @override
  void dispose() {
    _disposed = true;
    StudioClipboard.instance.removeListener(_safeNotify);
    _debounceTimer?.cancel();
    simulatorStitchNotifier.dispose();
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void clearError() {
    if (_lastError == null) return;
    _lastError = null;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Machine preset sync
  // ---------------------------------------------------------------------------

  void updateMachinePreset(MachinePreset preset) {
    if (_machinePreset == preset) return;
    _machinePreset = preset;
    if (_items.isEmpty) {
      _targetWidthMm = preset.safeDefaultTargetWidthMm;
      _targetHeightMm = _targetWidthMm;
      _traceConfig = copyTraceConfig(
        _traceConfig,
        targetWidthMm: _targetWidthMm,
      );
      _safeNotify();
      return;
    }
    _scheduleRegenerate(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // History (Undo / Redo)
  // ---------------------------------------------------------------------------

  void markDirty() {
    _currentRevision = ++_revisionSeq;
    _safeNotify();
  }

  void markSaved({String? fileName, String? filePath}) {
    _savedRevision = _currentRevision;
    if (fileName != null) _sourceFileName = fileName;
    if (filePath != null && filePath.trim().isNotEmpty) {
      final normalized = normalizeProjectPath(filePath);
      _projectFilePath = normalized;
      _projectId = canonicalProjectPathKey(normalized);
    }
    _safeNotify();
  }

  _StudioSnapshot _captureSnapshot() => _StudioSnapshot(
        items: List<StudioItem>.from(_items),
        selectedObjectIds: Set<String>.from(_selectedObjectIds),
        baseWidthMm: _baseWidthMm,
        baseHeightMm: _baseHeightMm,
        baseCenterX: _baseCenterX,
        baseCenterY: _baseCenterY,
        targetWidthMm: _targetWidthMm,
        targetHeightMm: _targetHeightMm,
        rotationDeg: _rotationDeg,
        offsetXMm: _offsetXMm,
        offsetYMm: _offsetYMm,
        designLabel: _designLabel,
        revision: _currentRevision,
        activeThreadBrand: _activeThreadBrand,
        activeFabricPresetId: _activeFabricPresetId,
        colorways: List<StudioColorway>.from(_colorways),
        activeColorwayId: _activeColorwayId,
        documentSwatches: List<DocumentSwatch>.from(_documentSwatches),
        layers: List<StudioLayer>.from(_layers),
        artboards: List<StudioArtboard>.from(_artboards),
        activeArtboardId: _activeArtboardId,
        guides: List<RulerGuide>.from(_guides),
      );

  void _pushUndo() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }
    _redoStack.clear();
    _currentRevision = ++_revisionSeq;
  }

  void _applySnapshot(_StudioSnapshot snap) {
    _items = List<StudioItem>.from(snap.items);
    _selectedObjectIds = Set<String>.from(snap.selectedObjectIds);
    _selectedNodeHandle = null;
    _baseWidthMm = snap.baseWidthMm;
    _baseHeightMm = snap.baseHeightMm;
    _baseCenterX = snap.baseCenterX;
    _baseCenterY = snap.baseCenterY;
    _targetWidthMm = snap.targetWidthMm;
    _targetHeightMm = snap.targetHeightMm;
    _rotationDeg = snap.rotationDeg;
    _offsetXMm = snap.offsetXMm;
    _offsetYMm = snap.offsetYMm;
    _designLabel = snap.designLabel;
    _currentRevision = snap.revision;
    _activeThreadBrand = snap.activeThreadBrand;
    _activeFabricPresetId = snap.activeFabricPresetId;
    _colorways = List<StudioColorway>.from(snap.colorways);
    _activeColorwayId = snap.activeColorwayId;
    _documentSwatches = List<DocumentSwatch>.from(snap.documentSwatches);
    _layers = List<StudioLayer>.from(snap.layers);
    _artboards = List<StudioArtboard>.from(snap.artboards);
    _activeArtboardId = snap.activeArtboardId;
    _guides = List<RulerGuide>.from(snap.guides);
    _rebuildTransformedObjects();
  }

  Future<void> undo() async {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    final snap = _undoStack.removeLast();
    _applySnapshot(snap);
    _safeNotify();
    await regenerateStitches(immediate: true);
  }

  Future<void> redo() async {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    final snap = _redoStack.removeLast();
    _applySnapshot(snap);
    _safeNotify();
    await regenerateStitches(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // Import & Tracing
  // ---------------------------------------------------------------------------

  Future<void> importImageBytes(
    Uint8List bytes, {
    required String fileName,
  }) async {
    _lastError = null;
    _isBusy = true;
    _safeNotify();

    try {
      final baseName = fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
      final traceTarget = _machinePreset.safeDefaultTargetWidthMm;
      final config = copyTraceConfig(_traceConfig, targetWidthMm: traceTarget);
      final doc = await engine.traceImage(imageBytes: bytes, config: config);

      _projectId = 'proj_${++_projectIdSeq}';
      _sourceImageBytes = bytes;
      _sourceSvgText = null;
      _sourceFileName = fileName;
      _projectFilePath = null;
      _isSvgSource = false;
      _traceConfig = config;
      _designLabel = sanitizeDesignLabel(baseName);
      _currentRevision = ++_revisionSeq;
      _savedRevision = -1;
      _applyVectorDocument(doc);
      await _runGenerateStitchesNow();
    } catch (e) {
      _lastError = e.toString();
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<void> importSvgText(
    String svgText, {
    required String fileName,
  }) async {
    _lastError = null;
    _isBusy = true;
    _safeNotify();

    try {
      final baseName = fileName.replaceAll(RegExp(r'\.[^.]+$'), '');
      final targetW = _machinePreset.safeDefaultTargetWidthMm;
      final doc = await engine.importSvg(
        svgText: svgText,
        targetWidthMm: targetW,
      );

      _projectId = 'proj_${++_projectIdSeq}';
      _sourceImageBytes = null;
      _sourceSvgText = svgText;
      _sourceFileName = fileName;
      _projectFilePath = null;
      _isSvgSource = true;
      _designLabel = sanitizeDesignLabel(baseName);
      _traceConfig = copyTraceConfig(_traceConfig, targetWidthMm: targetW);
      _currentRevision = ++_revisionSeq;
      _savedRevision = -1;
      _applyVectorDocument(doc);
      await _runGenerateStitchesNow();
    } catch (e) {
      _lastError = e.toString();
      _isBusy = false;
      _safeNotify();
    }
  }

  Future<void> loadBuiltInSample() async {
    final bytes = createSampleEmblemPng();
    await importImageBytes(bytes, fileName: 'sample_emblem.png');
  }

  Future<void> retraceSourceImage() async {
    if (_sourceImageBytes != null && !_isSvgSource) {
      _lastError = null;
      _isBusy = true;
      _safeNotify();
      try {
        final doc = await engine.traceImage(
          imageBytes: _sourceImageBytes!,
          config: _traceConfig,
        );
        _pushUndo();
        _applyVectorDocument(doc);
        await _runGenerateStitchesNow();
      } catch (e) {
        _lastError = e.toString();
        _isBusy = false;
        _safeNotify();
      }
    } else if (_sourceSvgText != null && _isSvgSource) {
      _lastError = null;
      _isBusy = true;
      _safeNotify();
      try {
        final doc = await engine.importSvg(
          svgText: _sourceSvgText!,
          targetWidthMm: _traceConfig.targetWidthMm,
        );
        _pushUndo();
        _applyVectorDocument(doc);
        await _runGenerateStitchesNow();
      } catch (e) {
        _lastError = e.toString();
        _isBusy = false;
        _safeNotify();
      }
    }
  }

  void updateTraceConfig(TraceConfig nextConfig) {
    _traceConfig = nextConfig;
    _safeNotify();
  }

  void _applyVectorDocument(VectorDocument doc) {
    _sourceWidthPx = doc.sourceWidthPx;
    _sourceHeightPx = doc.sourceHeightPx;

    final defaults = copyStitchParams(
      defaultStitchParams(),
      maxStitchLengthMm: math.min(3.0, _machinePreset.maxStitchLengthMm),
    );
    final rawObjects = studioObjectsFromVectorDocument(doc, defaults);
    final autoGroupId = rawObjects.length > 1 ? 'G1' : null;
    _items = rawObjects
        .map((o) => StudioItem(baseObject: o, groupId: autoGroupId))
        .toList();

    final bounds = computeObjectsBounds(rawObjects);
    final bw = math.max(0.0, bounds.maxX - bounds.minX);
    final bh = math.max(0.0, bounds.maxY - bounds.minY);
    _baseWidthMm = bw > 0 ? bw : doc.widthMm;
    _baseHeightMm = bh > 0 ? bh : doc.heightMm;
    _baseCenterX = (bounds.minX + bounds.maxX) * 0.5;
    _baseCenterY = (bounds.minY + bounds.maxY) * 0.5;

    final aspect = _baseWidthMm > 0 ? _baseHeightMm / _baseWidthMm : 1.0;
    final safeW = _machinePreset.safeTargetWidthForAspect(aspect);
    _targetWidthMm = safeW;
    _targetHeightMm = (safeW * aspect).clamp(5.0, 360.0);
    _rotationDeg = 0.0;
    _offsetXMm = 0.0;
    _offsetYMm = 0.0;
    _activeThreadBrand = ThreadBrand.brother;
    _activeFabricPresetId = null;
    _colorways = const [];
    _activeColorwayId = null;
    _documentSwatches = const [];
    _layers = const [];
    _artboards = const [];
    _activeArtboardId = null;
    _guides = const [];
    _isolatedGroupId = null;
    _isolatedLayerId = null;
    _angleUndoPushed = false;
    _selectedObjectIds = const {};
    _selectedNodeHandle = null;
    _draftPoints = const [];
    _bezierDraftAnchors = const [];
    _groupCounter = autoGroupId != null ? 1 : 0;
    _isDraggingNode = false;
    _isTranslatingObjects = false;
    _translateDragOriginCenterHoopMm = null;
    _simulatorTimeline = SimulatorTimeline.empty;
    simulatorStitchNotifier.value = 0;
    _simulatorPlaying = false;
    _undoStack.clear();
    _redoStack.clear();
    _rebuildTransformedObjects();
  }

  void _rebuildTransformedObjects() {
    final active = _items.where((i) => !i.excluded).toList(growable: false);
    if (active.isEmpty) {
      _transformedActiveObjects = const [];
      _activeBounds = const Bounds2D(minX: 0, minY: 0, maxX: 0, maxY: 0);
      return;
    }

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;

    _transformedActiveObjects = active
        .map(
          (i) => transformStudioObject(
            copyStudioObject(
              i.baseObject,
              hasFill: i.hasFill,
              strokeColorIndex: i.strokeColorIndex,
              strokeWidthMm: i.strokeWidthMm,
            ),
            centerX: _baseCenterX,
            centerY: _baseCenterY,
            scaleX: sx,
            scaleY: sy,
            rotationDeg: _rotationDeg,
          ),
        )
        .toList(growable: false);

    _activeBounds = computeObjectsBounds(_transformedActiveObjects);
  }

  // ---------------------------------------------------------------------------
  // Stitch Generation
  // ---------------------------------------------------------------------------

  void _scheduleRegenerate({bool immediate = false}) {
    _rebuildTransformedObjects();
    _debounceTimer?.cancel();
    if (immediate) {
      _runGenerateStitchesNow();
    } else {
      _safeNotify();
      _debounceTimer = Timer(_regenDebounce, () {
        _runGenerateStitchesNow();
      });
    }
  }

  Future<void> regenerateStitches({bool immediate = false}) async {
    _rebuildTransformedObjects();
    _debounceTimer?.cancel();
    if (immediate) {
      await _runGenerateStitchesNow();
    } else {
      _safeNotify();
      _debounceTimer = Timer(_regenDebounce, () {
        _runGenerateStitchesNow();
      });
    }
  }

  Future<void> _runGenerateStitchesNow() async {
    final nonce = ++_genNonce;
    final objects = _transformedActiveObjects;

    if (objects.isEmpty || objects.every((o) => !o.visible)) {
      _stitchPlan = null;
      _objectStitchCounts = const {};
      _simulatorTimeline = SimulatorTimeline.empty;
      simulatorStitchNotifier.value = 0;
      _simulatorPlaying = false;
      _isBusy = false;
      _safeNotify();
      return;
    }

    _isBusy = true;
    _lastError = null;
    _safeNotify();

    try {
      final plan = await engine.generateStitches(
        objects: objects,
        machine: machineConfigFromPreset(_machinePreset),
      );
      if (_disposed || nonce != _genNonce) return;

      final prevTotal = _simulatorTimeline.totalStitches;
      final wasAtEnd = simulatorStitchNotifier.value >= prevTotal;
      _stitchPlan = plan;
      _objectStitchCounts = _computeObjectStitchCounts(plan, objects);
      _simulatorTimeline = SimulatorTimeline.fromPlan(plan);
      if (!_simulatorVisible || wasAtEnd) {
        simulatorStitchNotifier.value = _simulatorTimeline.totalStitches;
      } else {
        simulatorStitchNotifier.value = simulatorStitchNotifier.value
            .clamp(0, _simulatorTimeline.totalStitches);
      }
      if (_simulatorTimeline.totalStitches == 0) {
        _simulatorPlaying = false;
      }
      _isBusy = false;
      _safeNotify();
    } catch (e) {
      if (_disposed || nonce != _genNonce) return;
      _lastError = e.toString();
      _isBusy = false;
      _safeNotify();
    }
  }

  Map<String, int> _computeObjectStitchCounts(
    StitchPlan plan,
    List<StudioObject> objects,
  ) {
    final areaById = <String, double>{
      for (final obj in objects) obj.id: math.max(0.01, objectTotalAreaMm2(obj)),
    };
    final counts = <String, int>{};

    for (final block in plan.blocks) {
      if (block.objectIds.isEmpty) continue;
      if (block.objectIds.length == 1) {
        final id = block.objectIds.first;
        counts[id] = (counts[id] ?? 0) + block.stitchCount;
        continue;
      }

      var totalArea = 0.0;
      for (final id in block.objectIds) {
        totalArea += areaById[id] ?? 1.0;
      }
      var remaining = block.stitchCount;
      for (var i = 0; i < block.objectIds.length; i++) {
        final id = block.objectIds[i];
        if (i == block.objectIds.length - 1) {
          counts[id] = (counts[id] ?? 0) + math.max(0, remaining);
        } else {
          final share =
              (block.stitchCount * ((areaById[id] ?? 1.0) / totalArea)).round();
          counts[id] = (counts[id] ?? 0) + share;
          remaining -= share;
        }
      }
    }
    return counts;
  }

  // ---------------------------------------------------------------------------
  // Dual-Mode Workspace, Tool & View Controls
  // ---------------------------------------------------------------------------

  /// Switches between Vector and Stitch workspace modes without modifying or
  /// discarding any objects or stitch data.
  void setWorkspaceMode(StudioWorkspaceMode mode) {
    if (_workspaceMode == mode) return;
    _workspaceMode = mode;
    _draftPoints = const [];
    _bezierDraftAnchors = const [];
    _isDraggingNode = false;
    if (mode == StudioWorkspaceMode.vector && isDrawingTool) {
      _activeTool = StudioTool.select;
    } else if (mode == StudioWorkspaceMode.stitch &&
        (_activeTool == StudioTool.boxSelect ||
            _activeTool == StudioTool.eraser ||
            _activeTool == StudioTool.knife ||
            _activeTool == StudioTool.drawBezier ||
            isVectorShapeTool)) {
      _activeTool = StudioTool.select;
    }
    _safeNotify();
  }

  void setActiveTool(StudioTool tool) {
    if (_activeTool == tool) return;
    _activeTool = tool;
    _draftPoints = const [];
    _bezierDraftAnchors = const [];
    _isDraggingNode = false;
    if (tool != StudioTool.nodeEdit) {
      _selectedNodeHandle = null;
    }
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Manual Drawing Tools (`R` Running, `S` Satin, `F` Tatami)
  // ---------------------------------------------------------------------------

  void setCustomDrawColor(BrotherThreadColor? color) {
    _customDrawColor = color;
    _safeNotify();
  }

  void addDraftPoint(Point2D designMm) {
    if (!isDrawingTool) return;
    if (_draftPoints.isNotEmpty) {
      final last = _draftPoints.last;
      final dx = designMm.x - last.x;
      final dy = designMm.y - last.y;
      if (math.sqrt(dx * dx + dy * dy) < 0.15) return;
    }
    _draftPoints = [..._draftPoints, designMm];
    _safeNotify();
  }

  void removeLastDraftPoint() {
    if (_draftPoints.isEmpty) return;
    _draftPoints = _draftPoints.sublist(0, _draftPoints.length - 1);
    _safeNotify();
  }

  void cancelDraft() {
    if (_draftPoints.isEmpty) return;
    _draftPoints = const [];
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Pen / Bézier Curve Tool (`B` in Vector mode)
  // ---------------------------------------------------------------------------

  void addBezierDraftAnchor(Point2D designMm) {
    if (!isBezierTool) return;
    if (_bezierDraftAnchors.isNotEmpty) {
      final last = _bezierDraftAnchors.last.position;
      final dx = designMm.x - last.x;
      final dy = designMm.y - last.y;
      if (math.sqrt(dx * dx + dy * dy) < 0.15) return;
    }
    _bezierDraftAnchors = [
      ..._bezierDraftAnchors,
      BezierAnchor(position: designMm, mode: BezierNodeMode.corner),
    ];
    _safeNotify();
  }

  void updateLastBezierDraftHandle(
    Point2D outHandleDesignMm, {
    bool breakSymmetry = false,
  }) {
    if (!isBezierTool || _bezierDraftAnchors.isEmpty) return;
    final last = _bezierDraftAnchors.last;
    final dx = outHandleDesignMm.x - last.position.x;
    final dy = outHandleDesignMm.y - last.position.y;
    if (math.sqrt(dx * dx + dy * dy) < 0.15) return;

    final updated = breakSymmetry
        ? last.copyWith(
            outHandle: outHandleDesignMm,
            mode: BezierNodeMode.corner,
          )
        : BezierAnchor(
            position: last.position,
            outHandle: outHandleDesignMm,
            inHandle: Point2D(
              x: last.position.x - dx,
              y: last.position.y - dy,
            ),
            mode: BezierNodeMode.symmetric,
          );
    _bezierDraftAnchors = [
      ..._bezierDraftAnchors.sublist(0, _bezierDraftAnchors.length - 1),
      updated,
    ];
    _safeNotify();
  }

  void removeLastBezierDraftAnchor() {
    if (_bezierDraftAnchors.isEmpty) return;
    _bezierDraftAnchors =
        _bezierDraftAnchors.sublist(0, _bezierDraftAnchors.length - 1);
    _safeNotify();
  }

  void cancelBezierDraft() {
    if (_bezierDraftAnchors.isEmpty) return;
    _bezierDraftAnchors = const [];
    _safeNotify();
  }

  bool commitBezierDraft({required bool closed}) {
    if (closed ? !canCloseBezier : !canFinishBezierOpen) return false;

    final hasExisting = _items.isNotEmpty;
    final sx = hasExisting && _baseWidthMm > 1e-4
        ? _targetWidthMm / _baseWidthMm
        : 1.0;
    final sy = hasExisting && _baseHeightMm > 1e-4
        ? _targetHeightMm / _baseHeightMm
        : 1.0;

    Point2D toBase(Point2D p) => hasExisting
        ? inverseTransformPoint(
            p,
            centerX: _baseCenterX,
            centerY: _baseCenterY,
            scaleX: sx,
            scaleY: sy,
            rotationDeg: _rotationDeg,
          )
        : p;

    final baseAnchors = _bezierDraftAnchors
        .map(
          (a) => BezierAnchor(
            position: toBase(a.position),
            inHandle: a.inHandle == null ? null : toBase(a.inHandle!),
            outHandle: a.outHandle == null ? null : toBase(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false);

    final basePath = StudioBezierPath(anchors: baseAnchors, closed: closed);
    final flattened = flattenBezierPath(basePath, toleranceMm: 0.08);
    if (closed && flattened.length < 3) return false;
    if (!closed && flattened.length < 2) return false;

    final area = closed ? computeRingAreaMm2(flattened) : -1.0;
    if (closed && area < 0.05) return false;

    final color = activeDrawColor;
    final sampled = _sampledStyle;
    final swatch = sampled?.swatch ?? ThreadSwatch.fromBrother(color);
    final stitchType =
        closed ? StitchType.tatamiFill : StitchType.runningStitch;
    final baseParams = sampled?.stitchParams ?? defaultStitchParams();
    final params = copyStitchParams(
      baseParams,
      maxStitchLengthMm: math.min(
        baseParams.maxStitchLengthMm,
        _machinePreset.maxStitchLengthMm,
      ),
    );
    final effectiveHasFill = closed ? (sampled?.hasFill ?? true) : false;
    final effectiveStrokeIdx =
        closed ? sampled?.strokeColorIndex : (sampled?.strokeColorIndex ?? swatch.brotherFallbackIndex);
    final effectiveStrokeWidth =
        closed ? (sampled?.strokeWidthMm ?? 0.0) : (sampled?.strokeWidthMm ?? 0.6);
    final newObj = StudioObject(
      id: 'manual_${++_manualIdCounter}',
      brotherIndex: swatch.brotherFallbackIndex,
      brotherName: swatch.name,
      colorR: swatch.r,
      colorG: swatch.g,
      colorB: swatch.b,
      visible: true,
      isDarkOutline: swatch.brotherFallbackIndex == 20 && !closed,
      stitchType: stitchType,
      polygons: [
        Polygon2D(outer: flattened, holes: const [], areaMm2: area),
      ],
      params: params,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );
    final newItem = StudioItem(
      baseObject: newObj,
      bezierPath: basePath,
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );

    _pushUndo();
    if (!hasExisting) {
      final b = objectBounds(newObj);
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = [newItem];
    } else {
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _items = [..._items, newItem];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }

    _bezierDraftAnchors = const [];
    _selectedObjectIds = {newObj.id};
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }


  /// Switches the selected Bézier anchor node mode (`corner` / `smooth` /
  /// `symmetric`), re-flattens its polygon ring, and regenerates stitches.
  bool setSelectedBezierNodeMode(BezierNodeMode mode) {
    final ref = _selectedNodeHandle;
    if (ref == null) return false;
    final idx = _items.indexWhere((i) => i.id == ref.objectId);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return false;
    final bp = _items[idx].bezierPath;
    if (bp == null || ref.pointIndex < 0 || ref.pointIndex >= bp.anchors.length) {
      return false;
    }
    final current = bp.anchors[ref.pointIndex];
    if (current.mode == mode) return false;

    final nextAnchor = convertAnchorMode(current, mode);
    final nextAnchors = List<BezierAnchor>.from(bp.anchors);
    nextAnchors[ref.pointIndex] = nextAnchor;
    final nextPath = bp.copyWith(anchors: nextAnchors);
    final flattened = flattenBezierPath(nextPath, toleranceMm: 0.08);
    if (nextPath.closed && flattened.length < 3) return false;
    if (!nextPath.closed && flattened.length < 2) return false;

    _pushUndo();
    final item = _items[idx];
    final nextArea = nextPath.closed ? computeRingAreaMm2(flattened) : -1.0;
    final nextObj = copyStudioObject(
      item.baseObject,
      polygons: [
        Polygon2D(outer: flattened, holes: const [], areaMm2: nextArea),
      ],
    );
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(baseObject: nextObj, bezierPath: nextPath);
    _items = nextItems;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  bool commitDraft({bool forceClosed = false}) {
    if (!canFinishDraft) return false;

    final hasExisting = _items.isNotEmpty;
    final sx = hasExisting && _baseWidthMm > 1e-4
        ? _targetWidthMm / _baseWidthMm
        : 1.0;
    final sy = hasExisting && _baseHeightMm > 1e-4
        ? _targetHeightMm / _baseHeightMm
        : 1.0;

    final basePts = hasExisting
        ? _draftPoints
            .map(
              (p) => inverseTransformPoint(
                p,
                centerX: _baseCenterX,
                centerY: _baseCenterY,
                scaleX: sx,
                scaleY: sy,
                rotationDeg: _rotationDeg,
              ),
            )
            .toList(growable: false)
        : List<Point2D>.from(_draftPoints);

    final StitchType stitchType;
    final Polygon2D polygon;
    switch (_activeTool) {
      case StudioTool.drawTatami:
        final area = computeRingAreaMm2(basePts);
        if (area < 0.05) return false;
        stitchType = StitchType.tatamiFill;
        polygon = Polygon2D(
          outer: basePts,
          holes: const [],
          areaMm2: area,
        );
      case StudioTool.drawSatin:
        stitchType = StitchType.satinColumn;
        final close = forceClosed && basePts.length >= 3;
        polygon = Polygon2D(
          outer: basePts,
          holes: const [],
          areaMm2: close ? math.max(0.01, computeRingAreaMm2(basePts)) : -1.0,
        );
      case StudioTool.drawRunning:
        stitchType = StitchType.runningStitch;
        final close = forceClosed && basePts.length >= 3;
        polygon = Polygon2D(
          outer: basePts,
          holes: const [],
          areaMm2: close ? math.max(0.01, computeRingAreaMm2(basePts)) : -1.0,
        );
      default:
        return false;
    }

    final color = activeDrawColor;
    final sampled = _sampledStyle;
    final swatch = sampled?.swatch ?? ThreadSwatch.fromBrother(color);
    final baseParams = sampled?.stitchParams ?? defaultStitchParams();
    final params = copyStitchParams(
      baseParams,
      maxStitchLengthMm: math.min(
        baseParams.maxStitchLengthMm,
        _machinePreset.maxStitchLengthMm,
      ),
    );
    final isFillTool = stitchType == StitchType.tatamiFill ||
        stitchType == StitchType.tatamiWithOutline;
    final effectiveHasFill = isFillTool ? (sampled?.hasFill ?? true) : false;
    final effectiveStrokeIdx = isFillTool
        ? sampled?.strokeColorIndex
        : (sampled?.strokeColorIndex ?? swatch.brotherFallbackIndex);
    final effectiveStrokeWidth = isFillTool
        ? (sampled?.strokeWidthMm ?? 0.0)
        : ((sampled?.strokeWidthMm ?? 0.0) > 0 ? sampled!.strokeWidthMm : 0.6);
    final newObj = StudioObject(
      id: 'manual_${++_manualIdCounter}',
      brotherIndex: swatch.brotherFallbackIndex,
      brotherName: swatch.name,
      colorR: swatch.r,
      colorG: swatch.g,
      colorB: swatch.b,
      visible: true,
      isDarkOutline: swatch.brotherFallbackIndex == 20 &&
          stitchType != StitchType.tatamiFill,
      stitchType: stitchType,
      polygons: [polygon],
      params: params,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );
    final newItem = StudioItem(
      baseObject: newObj,
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );

    _pushUndo();
    if (!hasExisting) {
      final b = objectBounds(newObj);
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = [newItem];
    } else {
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _items = [..._items, newItem];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }

    _draftPoints = const [];
    _selectedObjectIds = {newObj.id};
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Commits a rounded or sharp rectangle storing live-editable [StudioRectMeta]
  /// in base coordinates so corner radius can be adjusted later in InspectorPanel.
  bool commitRectangleShape(
    double x0DesignMm,
    double y0DesignMm,
    double x1DesignMm,
    double y1DesignMm, {
    double? cornerRadiusMm,
  }) {
    final rDesign = (cornerRadiusMm ?? _rectCornerRadiusMm).clamp(0.0, 50.0);
    final hasExisting = _items.isNotEmpty;
    final p0 = hasExisting
        ? _designToBasePoint(Point2D(x: x0DesignMm, y: y0DesignMm))
        : Point2D(x: x0DesignMm, y: y0DesignMm);
    final p1 = hasExisting
        ? _designToBasePoint(Point2D(x: x1DesignMm, y: y1DesignMm))
        : Point2D(x: x1DesignMm, y: y1DesignMm);
    final left = math.min(p0.x, p1.x);
    final right = math.max(p0.x, p1.x);
    final top = math.min(p0.y, p1.y);
    final bottom = math.max(p0.y, p1.y);
    final w = right - left;
    final h = bottom - top;
    if (w < 0.2 || h < 0.2) return false;
    final clampedR = rDesign.clamp(0.0, math.min(w, h) * 0.5);
    final ring = buildRoundedRectangleRing(
      left,
      top,
      right,
      bottom,
      cornerRadiusMm: clampedR,
    );
    final area = computeRingAreaMm2(ring);
    if (area < 0.05) return false;
    final meta = StudioRectMeta(
      x: left,
      y: top,
      widthMm: w,
      heightMm: h,
      cornerRadiusMm: clampedR,
    );

    final color = activeDrawColor;
    final sampled = _sampledStyle;
    final swatch = sampled?.swatch ?? ThreadSwatch.fromBrother(color);
    final baseParams = sampled?.stitchParams ?? defaultStitchParams();
    final params = copyStitchParams(
      baseParams,
      maxStitchLengthMm: math.min(
        baseParams.maxStitchLengthMm,
        _machinePreset.maxStitchLengthMm,
      ),
    );
    final effectiveHasFill = sampled?.hasFill ?? true;
    final effectiveStrokeIdx = sampled?.strokeColorIndex;
    final effectiveStrokeWidth = sampled?.strokeWidthMm ?? 0.0;
    final effectiveStitchType = sampled != null &&
            (sampled.stitchType == StitchType.tatamiFill ||
                sampled.stitchType == StitchType.tatamiWithOutline)
        ? sampled.stitchType
        : StitchType.tatamiFill;
    final newObj = StudioObject(
      id: 'manual_${++_manualIdCounter}',
      brotherIndex: swatch.brotherFallbackIndex,
      brotherName: swatch.name,
      colorR: swatch.r,
      colorG: swatch.g,
      colorB: swatch.b,
      visible: true,
      isDarkOutline: false,
      stitchType: effectiveStitchType,
      polygons: [Polygon2D(outer: ring, holes: const [], areaMm2: area)],
      params: params,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );
    final newItem = StudioItem(
      baseObject: newObj,
      rectMeta: meta,
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );

    _pushUndo();
    if (!hasExisting) {
      final b = objectBounds(newObj);
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = [newItem];
    } else {
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _items = [..._items, newItem];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }
    _selectedObjectIds = {newObj.id};
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Updates the corner radius of the single selected rectangle with [StudioRectMeta].
  bool updateSelectedRectCornerRadius(
    double radiusMm, {
    bool immediate = true,
  }) {
    final item = singleSelectedItem;
    if (item == null || item.locked || item.rectMeta == null) return false;
    final meta = item.rectMeta!;
    final clamped = radiusMm.clamp(0.0, meta.maxCornerRadiusMm);
    if ((clamped - meta.cornerRadiusMm).abs() < 1e-4) return false;
    final nextMeta = meta.copyWith(cornerRadiusMm: clamped);
    final ring = buildRoundedRectangleRing(
      nextMeta.x,
      nextMeta.y,
      nextMeta.x + nextMeta.widthMm,
      nextMeta.y + nextMeta.heightMm,
      cornerRadiusMm: nextMeta.cornerRadiusMm,
    );
    final area = computeRingAreaMm2(ring);
    if (immediate) {
      _pushUndo();
    } else {
      _currentRevision = ++_revisionSeq;
    }
    _items = _items.map((it) {
      if (it.id != item.id) return it;
      return it.copyWith(
        rectMeta: nextMeta,
        baseObject: copyStudioObject(
          it.baseObject,
          polygons: [Polygon2D(outer: ring, holes: const [], areaMm2: area)],
        ),
      );
    }).toList();
    _scheduleRegenerate(immediate: immediate);
    return true;
  }

  /// Commits a 2-point open line primitive (`runningStitch`) onto the hoop.
  bool commitLineShape(Point2D startDesignMm, Point2D endDesignMm) {
    final dx = endDesignMm.x - startDesignMm.x;
    final dy = endDesignMm.y - startDesignMm.y;
    if (math.sqrt(dx * dx + dy * dy) < 0.4) return false;
    final hasExisting = _items.isNotEmpty;
    final p0 = hasExisting ? _designToBasePoint(startDesignMm) : startDesignMm;
    final p1 = hasExisting ? _designToBasePoint(endDesignMm) : endDesignMm;
    final color = activeDrawColor;
    final sampled = _sampledStyle;
    final swatch = sampled?.swatch ?? ThreadSwatch.fromBrother(color);
    final baseParams = sampled?.stitchParams ?? defaultStitchParams();
    final params = copyStitchParams(
      baseParams,
      maxStitchLengthMm: math.min(
        baseParams.maxStitchLengthMm,
        _machinePreset.maxStitchLengthMm,
      ),
    );
    final strokeW =
        (sampled?.strokeWidthMm ?? 0.0) > 0 ? sampled!.strokeWidthMm : 0.8;
    final strokeIdx = sampled?.strokeColorIndex ?? swatch.brotherFallbackIndex;
    final newObj = StudioObject(
      id: 'manual_${++_manualIdCounter}',
      brotherIndex: swatch.brotherFallbackIndex,
      brotherName: swatch.name,
      colorR: swatch.r,
      colorG: swatch.g,
      colorB: swatch.b,
      visible: true,
      isDarkOutline: swatch.brotherFallbackIndex == 20,
      stitchType: StitchType.runningStitch,
      polygons: [
        Polygon2D(outer: [p0, p1], holes: const [], areaMm2: -1.0),
      ],
      params: params,
      hasFill: false,
      strokeColorIndex: strokeIdx,
      strokeWidthMm: strokeW,
    );
    final newItem = StudioItem(
      baseObject: newObj,
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
      hasFill: false,
      strokeColorIndex: strokeIdx,
      strokeWidthMm: strokeW,
    );
    _pushUndo();
    if (!hasExisting) {
      final b = objectBounds(newObj);
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = [newItem];
    } else {
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _items = [..._items, newItem];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }
    _selectedObjectIds = {newObj.id};
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Commits a closed vector shape primitive (Rectangle, Ellipse, Polygon/Star)
  /// directly onto the active hoop in design-mm coordinates and regenerates
  /// stitches seamlessly.
  bool commitVectorShape(List<Point2D> designPts) {
    if (designPts.length < 3) return false;

    final hasExisting = _items.isNotEmpty;
    final sx = hasExisting && _baseWidthMm > 1e-4
        ? _targetWidthMm / _baseWidthMm
        : 1.0;
    final sy = hasExisting && _baseHeightMm > 1e-4
        ? _targetHeightMm / _baseHeightMm
        : 1.0;

    final basePts = hasExisting
        ? designPts
            .map(
              (p) => inverseTransformPoint(
                p,
                centerX: _baseCenterX,
                centerY: _baseCenterY,
                scaleX: sx,
                scaleY: sy,
                rotationDeg: _rotationDeg,
              ),
            )
            .toList(growable: false)
        : List<Point2D>.from(designPts);

    final area = computeRingAreaMm2(basePts);
    if (area < 0.05) return false;

    final color = activeDrawColor;
    final sampled = _sampledStyle;
    final swatch = sampled?.swatch ?? ThreadSwatch.fromBrother(color);
    final baseParams = sampled?.stitchParams ?? defaultStitchParams();
    final params = copyStitchParams(
      baseParams,
      maxStitchLengthMm: math.min(
        baseParams.maxStitchLengthMm,
        _machinePreset.maxStitchLengthMm,
      ),
    );
    final effectiveHasFill = sampled?.hasFill ?? true;
    final effectiveStrokeIdx = sampled?.strokeColorIndex;
    final effectiveStrokeWidth = sampled?.strokeWidthMm ?? 0.0;
    final effectiveStitchType = sampled != null &&
            (sampled.stitchType == StitchType.tatamiFill ||
                sampled.stitchType == StitchType.tatamiWithOutline)
        ? sampled.stitchType
        : StitchType.tatamiFill;
    final newObj = StudioObject(
      id: 'manual_${++_manualIdCounter}',
      brotherIndex: swatch.brotherFallbackIndex,
      brotherName: swatch.name,
      colorR: swatch.r,
      colorG: swatch.g,
      colorB: swatch.b,
      visible: true,
      isDarkOutline: false,
      stitchType: effectiveStitchType,
      polygons: [
        Polygon2D(outer: basePts, holes: const [], areaMm2: area),
      ],
      params: params,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );
    final newItem = StudioItem(
      baseObject: newObj,
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );

    _pushUndo();
    if (!hasExisting) {
      final b = objectBounds(newObj);
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = [newItem];
    } else {
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _items = [..._items, newItem];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }

    _selectedObjectIds = {newObj.id};
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Phase 10B: Pencil / Freehand, Path Eraser & Expand Stroke
  // ---------------------------------------------------------------------------

  /// Simplifies a captured freehand stroke via Rust RDP and commits it as an
  /// editable open (`runningStitch`) or closed (`tatamiFill`) vector path.
  Future<bool> commitFreehandPath(
    List<Point2D> designPts, {
    required bool closed,
  }) async {
    if (designPts.length < (closed ? 3 : 2)) return false;

    final hasExisting = _items.isNotEmpty;
    final sx = hasExisting && _baseWidthMm > 1e-4
        ? _targetWidthMm / _baseWidthMm
        : 1.0;
    final sy = hasExisting && _baseHeightMm > 1e-4
        ? _targetHeightMm / _baseHeightMm
        : 1.0;
    final avgScale = ((sx + sy) * 0.5).abs();
    final baseTol = _pencilSmoothMm / math.max(1e-4, avgScale);

    final basePts = hasExisting
        ? designPts.map(_designToBasePoint).toList(growable: false)
        : List<Point2D>.from(designPts);
    final rawPoly = Polygon2D(
      outer: basePts,
      holes: const [],
      areaMm2: closed ? math.max(0.05, computeRingAreaMm2(basePts)) : -1.0,
    );

    List<Polygon2D> simplifiedPolys;
    try {
      simplifiedPolys = await engine.simplifyPolygons(
        polygons: [rawPoly],
        toleranceMm: baseTol,
      );
      if (_disposed) return false;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return false;
    }

    if (simplifiedPolys.isEmpty) return false;
    final finalPts = simplifiedPolys.first.outer;
    if (closed && finalPts.length < 3) return false;
    if (!closed && finalPts.length < 2) return false;
    final area = closed ? computeRingAreaMm2(finalPts) : -1.0;
    if (closed && area < 0.05) return false;

    final color = activeDrawColor;
    final sampled = _sampledStyle;
    final swatch = sampled?.swatch ?? ThreadSwatch.fromBrother(color);
    final baseParams = sampled?.stitchParams ?? defaultStitchParams();
    final params = copyStitchParams(
      baseParams,
      maxStitchLengthMm: math.min(
        baseParams.maxStitchLengthMm,
        _machinePreset.maxStitchLengthMm,
      ),
    );
    final effectiveHasFill = closed ? (sampled?.hasFill ?? true) : false;
    final effectiveStrokeIdx = closed
        ? sampled?.strokeColorIndex
        : (sampled?.strokeColorIndex ?? swatch.brotherFallbackIndex);
    final effectiveStrokeWidth = closed
        ? (sampled?.strokeWidthMm ?? 0.0)
        : ((sampled?.strokeWidthMm ?? 0.0) > 0 ? sampled!.strokeWidthMm : 0.8);
    final newObj = StudioObject(
      id: 'manual_${++_manualIdCounter}',
      brotherIndex: swatch.brotherFallbackIndex,
      brotherName: swatch.name,
      colorR: swatch.r,
      colorG: swatch.g,
      colorB: swatch.b,
      visible: true,
      isDarkOutline: swatch.brotherFallbackIndex == 20 && !closed,
      stitchType: closed ? StitchType.tatamiFill : StitchType.runningStitch,
      polygons: [
        Polygon2D(outer: finalPts, holes: const [], areaMm2: area),
      ],
      params: params,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );
    final newItem = StudioItem(
      baseObject: newObj,
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
      hasFill: effectiveHasFill,
      strokeColorIndex: effectiveStrokeIdx,
      strokeWidthMm: effectiveStrokeWidth,
    );

    _pushUndo();
    if (!hasExisting) {
      final b = objectBounds(newObj);
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = [newItem];
    } else {
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _items = [..._items, newItem];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }

    _selectedObjectIds = {newObj.id};
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Carves geometry along a dragged circular brush stroke (`brushDesignMm`)
  /// from unlocked visible selected items (or all unlocked visible items
  /// overlapping the brush stroke if nothing is selected).
  Future<int> applyPathEraserStroke(
    List<Point2D> brushDesignMm, {
    double? radiusMm,
  }) async {
    if (brushDesignMm.isEmpty) return 0;
    final rDesign = (radiusMm ?? _pathEraserRadiusMm).clamp(0.5, 10.0);
    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final avgScale = ((sx + sy) * 0.5).abs();
    final baseRadius = rDesign / math.max(1e-4, avgScale);
    final baseBrush =
        brushDesignMm.map(_designToBasePoint).toList(growable: false);

    // Compute brush bbox in base space for quick rejection.
    var bMinX = double.infinity;
    var bMinY = double.infinity;
    var bMaxX = double.negativeInfinity;
    var bMaxY = double.negativeInfinity;
    for (final p in baseBrush) {
      if (p.x < bMinX) bMinX = p.x;
      if (p.y < bMinY) bMinY = p.y;
      if (p.x > bMaxX) bMaxX = p.x;
      if (p.y > bMaxY) bMaxY = p.y;
    }
    bMinX -= baseRadius;
    bMinY -= baseRadius;
    bMaxX += baseRadius;
    bMaxY += baseRadius;

    final pool = (_selectedObjectIds.isNotEmpty
            ? _items.where(
                (i) =>
                    !i.excluded &&
                    !i.locked &&
                    i.visible &&
                    _selectedObjectIds.contains(i.id) &&
                    i.baseObject.polygons.isNotEmpty,
              )
            : _items.where(
                (i) =>
                    !i.excluded &&
                    !i.locked &&
                    i.visible &&
                    i.baseObject.polygons.isNotEmpty,
              ))
        .where((i) {
      final ob = objectBounds(i.baseObject);
      return !(ob.maxX < bMinX ||
          ob.minX > bMaxX ||
          ob.maxY < bMinY ||
          ob.minY > bMaxY);
    }).toList(growable: false);
    if (pool.isEmpty) return 0;

    // Build cutter polygon for closed shapes.
    List<Polygon2D> cutter;
    try {
      if (baseBrush.length == 1) {
        final c = baseBrush.first;
        final ring = buildEllipseRing(
          c.x - baseRadius,
          c.y - baseRadius,
          c.x + baseRadius,
          c.y + baseRadius,
          segments: 24,
        );
        cutter = [
          Polygon2D(
            outer: ring,
            holes: const [],
            areaMm2: computeRingAreaMm2(ring),
          ),
        ];
      } else {
        cutter = await engine.offsetPolygons(
          polygons: [
            Polygon2D(outer: baseBrush, holes: const [], areaMm2: -1.0),
          ],
          deltaMm: baseRadius,
        );
      }
      if (_disposed || cutter.isEmpty) return 0;

      final replacements = <String, List<Polygon2D>>{};
      final fullyErased = <String>{};

      for (final item in pool) {
        final closedPolys = item.baseObject.polygons
            .where((p) => !isOpenPolygon(p))
            .toList(growable: false);
        final openPolys = item.baseObject.polygons
            .where(isOpenPolygon)
            .toList(growable: false);
        final nextPolys = <Polygon2D>[];
        var changed = false;

        if (closedPolys.isNotEmpty) {
          final carved = await engine.booleanPolygons(
            subject: closedPolys,
            clip: cutter,
            op: BooleanOpKind.difference,
          );
          if (_disposed) return 0;
          final beforeArea = closedPolys.fold<double>(
            0.0,
            (sum, p) => sum + p.areaMm2.abs(),
          );
          final afterArea = carved.fold<double>(
            0.0,
            (sum, p) => sum + p.areaMm2.abs(),
          );
          if ((afterArea - beforeArea).abs() > 0.01) {
            changed = true;
          }
          nextPolys.addAll(carved);
        }

        for (final op in openPolys) {
          final pieces =
              eraseOpenPolylineWithBrush(op.outer, baseBrush, baseRadius);
          if (pieces.length != 1 || pieces.first.length != op.outer.length) {
            changed = true;
          }
          for (final piece in pieces) {
            nextPolys.add(
              Polygon2D(outer: piece, holes: const [], areaMm2: -1.0),
            );
          }
        }

        if (!changed) continue;
        if (nextPolys.isEmpty) {
          fullyErased.add(item.id);
        } else {
          replacements[item.id] = nextPolys;
        }
      }

      if (replacements.isEmpty && fullyErased.isEmpty) return 0;

      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _pushUndo();
      final nextItems = <StudioItem>[];
      final touchedIds = <String>{};
      for (final item in _items) {
        if (fullyErased.contains(item.id)) {
          nextItems.add(item.copyWith(excluded: true));
          continue;
        }
        final nextPolys = replacements[item.id];
        if (nextPolys == null) {
          nextItems.add(item);
          continue;
        }
        touchedIds.add(item.id);
        // Split open polylines into separate editable items if carved into multiple.
        final allOpen = nextPolys.every(isOpenPolygon);
        if (allOpen && nextPolys.length > 1) {
          for (final p in nextPolys) {
            final newId = 'manual_${++_manualIdCounter}';
            nextItems.add(
              item.copyWith(
                baseObject: copyStudioObject(
                  item.baseObject,
                  id: newId,
                  polygons: [p],
                  satinRails: null,
                ),
                bezierPath: null,
                textMeta: null,
              ),
            );
            touchedIds.add(newId);
          }
          touchedIds.remove(item.id);
        } else {
          nextItems.add(
            item.copyWith(
              baseObject: copyStudioObject(
                item.baseObject,
                polygons: nextPolys,
                satinRails: null,
              ),
              bezierPath: null,
              textMeta: null,
            ),
          );
        }
      }

      _items = nextItems;
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return replacements.length + fullyErased.length;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return 0;
    }
  }

  /// Converts unlocked selected strokes (or open paths) into closed filled
  /// outline polygons via Rust `cavalier_contours`.
  Future<int> expandSelectedStrokes() async {
    final targets = _items
        .where(
          (i) =>
              !i.excluded &&
              !i.locked &&
              _selectedObjectIds.contains(i.id) &&
              i.baseObject.polygons.isNotEmpty &&
              (i.hasStroke || i.baseObject.polygons.any(isOpenPolygon)),
        )
        .toList(growable: false);
    if (targets.isEmpty) return 0;

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final avgScale = ((sx + sy) * 0.5).abs();

    final expandedMap = <String, List<Polygon2D>>{};
    try {
      for (final item in targets) {
        final wDesign = item.strokeWidthMm > 0 ? item.strokeWidthMm : 0.8;
        final wBase = wDesign / math.max(1e-4, avgScale);
        final polys = await engine.expandStrokePolygons(
          polygons: item.baseObject.polygons,
          strokeWidthMm: wBase,
        );
        if (_disposed) return 0;
        if (polys.isNotEmpty) {
          expandedMap[item.id] = polys;
        }
      }
      if (expandedMap.isEmpty) return 0;

      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _pushUndo();
      final nextItems = <StudioItem>[];
      final newSelectedIds = <String>{};

      for (final item in _items) {
        final polys = expandedMap[item.id];
        if (polys == null) {
          nextItems.add(item);
          continue;
        }
        final strokeSwatch = item.strokeColorIndex != null
            ? ThreadSwatch.fromBrother(
                BrotherPalette.byIndex(item.strokeColorIndex!),
              )
            : item.threadSwatch;
        final hasClosedFill =
            item.hasFill && item.baseObject.polygons.any((p) => !isOpenPolygon(p));
        if (hasClosedFill) {
          // Keep original fill-only shape and add expanded stroke right above.
          final cleanedOrig = item.copyWith(
            strokeColorIndex: null,
            strokeWidthMm: 0.0,
            baseObject: copyStudioObject(
              item.baseObject,
              strokeColorIndex: null,
              strokeWidthMm: 0.0,
            ),
          );
          final newId = 'manual_${++_manualIdCounter}';
          final expandedItem = StudioItem(
            baseObject: copyStudioObject(
              item.baseObject,
              id: newId,
              brotherIndex: strokeSwatch.brotherFallbackIndex,
              brotherName: strokeSwatch.name,
              colorR: strokeSwatch.r,
              colorG: strokeSwatch.g,
              colorB: strokeSwatch.b,
              stitchType: StitchType.tatamiFill,
              polygons: polys,
              satinRails: null,
              hasFill: true,
              strokeColorIndex: null,
              strokeWidthMm: 0.0,
            ),
            threadBrand: strokeSwatch.brand,
            threadCode: strokeSwatch.code,
            threadName: strokeSwatch.name,
            fabricPresetId: item.fabricPresetId,
            hasFill: true,
            strokeColorIndex: null,
            strokeWidthMm: 0.0,
          );
          nextItems.add(cleanedOrig);
          nextItems.add(expandedItem);
          newSelectedIds.add(newId);
        } else {
          // Replace stroke-only / open shape with closed filled outline.
          final replaced = StudioItem(
            baseObject: copyStudioObject(
              item.baseObject,
              brotherIndex: strokeSwatch.brotherFallbackIndex,
              brotherName: strokeSwatch.name,
              colorR: strokeSwatch.r,
              colorG: strokeSwatch.g,
              colorB: strokeSwatch.b,
              stitchType: StitchType.tatamiFill,
              polygons: polys,
              satinRails: null,
              hasFill: true,
              strokeColorIndex: null,
              strokeWidthMm: 0.0,
            ),
            groupId: item.groupId,
            threadBrand: strokeSwatch.brand,
            threadCode: strokeSwatch.code,
            threadName: strokeSwatch.name,
            fabricPresetId: item.fabricPresetId,
            hasFill: true,
            strokeColorIndex: null,
            strokeWidthMm: 0.0,
          );
          nextItems.add(replaced);
          newSelectedIds.add(item.id);
        }
      }

      _items = nextItems;
      _selectedObjectIds = newSelectedIds;
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return expandedMap.length;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return 0;
    }
  }

  // ---------------------------------------------------------------------------
  // Phase 10A (v0.10.0): Eyedropper (I) & Offset Path
  // ---------------------------------------------------------------------------

  /// Samples fill/stroke color and stitch properties from [sourceObjectId],
  /// stores them for the next drawn shape, and applies them to all unlocked
  /// currently selected objects (if any).
  EyedropperSampleResult? sampleFromObject(String sourceObjectId) {
    StudioItem? source;
    for (final item in _items) {
      if (!item.excluded && item.id == sourceObjectId) {
        source = item;
        break;
      }
    }
    if (source == null) return null;

    final style = SampledStyle(
      swatch: source.threadSwatch,
      hasFill: source.hasFill,
      strokeColorIndex: source.strokeColorIndex,
      strokeWidthMm: source.strokeWidthMm,
      stitchType: source.stitchType,
      stitchParams: source.baseObject.params,
      fabricPresetId: source.fabricPresetId,
    );
    _sampledStyle = style;
    _customDrawColor = BrotherPalette.byIndex(source.brotherIndex);

    final targets = selectedItems
        .where((i) => !i.locked)
        .toList(growable: false);
    if (targets.isEmpty) {
      _safeNotify();
      return EyedropperSampleResult(
        sourceObjectId: source.id,
        style: style,
        appliedCount: 0,
      );
    }

    final targetIds = targets.map((i) => i.id).toSet();
    final sourceClosed =
        source.baseObject.polygons.any((p) => !isOpenPolygon(p));

    _pushUndo();
    _items = _items.map((item) {
      if (!targetIds.contains(item.id)) return item;
      final targetClosed =
          item.baseObject.polygons.any((p) => !isOpenPolygon(p));
      final copyStitchType =
          _workspaceMode == StudioWorkspaceMode.stitch ||
              sourceClosed == targetClosed;
      return item.copyWith(
        threadBrand: style.swatch.brand,
        threadCode: style.swatch.code,
        threadName: style.swatch.name,
        fabricPresetId: style.fabricPresetId,
        hasFill: style.hasFill,
        strokeColorIndex: style.strokeColorIndex,
        strokeWidthMm: style.strokeWidthMm,
        baseObject: copyStudioObject(
          item.baseObject,
          brotherIndex: style.swatch.brotherFallbackIndex,
          brotherName: style.swatch.name,
          colorR: style.swatch.r,
          colorG: style.swatch.g,
          colorB: style.swatch.b,
          hasFill: style.hasFill,
          strokeColorIndex: style.strokeColorIndex,
          strokeWidthMm: style.strokeWidthMm,
          stitchType: copyStitchType ? style.stitchType : item.stitchType,
          params: style.stitchParams,
        ),
      );
    }).toList();
    _syncActiveColorwayFromItems();
    _scheduleRegenerate(immediate: true);

    return EyedropperSampleResult(
      sourceObjectId: source.id,
      style: style,
      appliedCount: targets.length,
    );
  }

  /// Offsets unlocked selected objects outward (`deltaMm > 0`) or inward
  /// (`deltaMm < 0`) via Rust `cavalier_contours`. Returns the number of
  /// offset shapes created/updated.
  Future<int> offsetSelectedObjects({
    required double deltaMm,
    bool keepOriginal = true,
  }) async {
    if (deltaMm.abs() < 0.01) return 0;
    final targets = _items
        .where(
          (i) =>
              !i.excluded &&
              !i.locked &&
              _selectedObjectIds.contains(i.id) &&
              i.baseObject.polygons.isNotEmpty,
        )
        .toList(growable: false);
    if (targets.isEmpty) return 0;

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final avgScale = ((sx + sy) * 0.5).abs();
    final baseDelta = deltaMm / math.max(1e-4, avgScale);

    final results = <String, List<Polygon2D>>{};
    try {
      for (final item in targets) {
        final offsetPolys = await engine.offsetPolygons(
          polygons: item.baseObject.polygons,
          deltaMm: baseDelta,
        );
        if (_disposed) return 0;
        if (offsetPolys.isNotEmpty) {
          results[item.id] = offsetPolys;
        }
      }
      if (results.isEmpty) return 0;

      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

      _pushUndo();
      final newSelectedIds = <String>{};
      final nextItems = <StudioItem>[];

      for (final item in _items) {
        final offsetPolys = results[item.id];
        if (offsetPolys == null) {
          nextItems.add(item);
          continue;
        }
        final nextStitchType = item.stitchType == StitchType.runningStitch
            ? StitchType.tatamiFill
            : item.stitchType;
        if (keepOriginal) {
          final newId = 'manual_${++_manualIdCounter}';
          final created = item.copyWith(
            baseObject: copyStudioObject(
              item.baseObject,
              id: newId,
              stitchType: nextStitchType,
              polygons: offsetPolys,
              satinRails: null,
              hasFill: true,
            ),
            bezierPath: null,
            textMeta: null,
            hasFill: true,
            locked: false,
            excluded: false,
          );
          nextItems.add(item);
          nextItems.add(created);
          newSelectedIds.add(newId);
        } else {
          final replaced = item.copyWith(
            baseObject: copyStudioObject(
              item.baseObject,
              stitchType: nextStitchType,
              polygons: offsetPolys,
              satinRails: null,
              hasFill: true,
            ),
            bezierPath: null,
            textMeta: null,
            hasFill: true,
          );
          nextItems.add(replaced);
          newSelectedIds.add(item.id);
        }
      }

      _items = nextItems;
      _selectedObjectIds = newSelectedIds;
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return results.length;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return 0;
    }
  }

  /// Cuts unlocked target objects along `startDesignMm -> endDesignMm` via Rust.
  /// If objects are selected, only unlocked selected items are tested;
  /// otherwise all visible unlocked items are tested.
  /// Returns the number of resulting pieces when at least one object was cut.
  Future<int> applyKnifeCut(
    Point2D startDesignMm,
    Point2D endDesignMm,
  ) async {
    final dx = endDesignMm.x - startDesignMm.x;
    final dy = endDesignMm.y - startDesignMm.y;
    if (math.sqrt(dx * dx + dy * dy) < 0.5) return 0;

    final targets = (_selectedObjectIds.isNotEmpty
            ? _items.where(
                (i) =>
                    !i.excluded &&
                    !i.locked &&
                    i.visible &&
                    _selectedObjectIds.contains(i.id) &&
                    i.baseObject.polygons.isNotEmpty,
              )
            : _items.where(
                (i) =>
                    !i.excluded &&
                    !i.locked &&
                    i.visible &&
                    i.baseObject.polygons.isNotEmpty,
              ))
        .toList(growable: false);
    if (targets.isEmpty) return 0;

    final hasExisting = _items.isNotEmpty;
    final sx = hasExisting && _baseWidthMm > 1e-4
        ? _targetWidthMm / _baseWidthMm
        : 1.0;
    final sy = hasExisting && _baseHeightMm > 1e-4
        ? _targetHeightMm / _baseHeightMm
        : 1.0;
    final baseStart = hasExisting
        ? inverseTransformPoint(
            startDesignMm,
            centerX: _baseCenterX,
            centerY: _baseCenterY,
            scaleX: sx,
            scaleY: sy,
            rotationDeg: _rotationDeg,
          )
        : startDesignMm;
    final baseEnd = hasExisting
        ? inverseTransformPoint(
            endDesignMm,
            centerX: _baseCenterX,
            centerY: _baseCenterY,
            scaleX: sx,
            scaleY: sy,
            rotationDeg: _rotationDeg,
          )
        : endDesignMm;

    final cutResults = <String, List<List<Polygon2D>>>{};
    try {
      for (final item in targets) {
        final groups = await engine.knifeCutPolygons(
          polygons: item.baseObject.polygons,
          cutStart: baseStart,
          cutEnd: baseEnd,
        );
        if (_disposed) return 0;
        if (groups.isNotEmpty) {
          cutResults[item.id] = groups;
        }
      }
      if (cutResults.isEmpty) return 0;

      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

      _pushUndo();
      final nextItems = <StudioItem>[];
      final newSelectedIds = <String>{};
      var piecesCreated = 0;

      for (final item in _items) {
        final groups = cutResults[item.id];
        if (groups == null) {
          nextItems.add(item);
          continue;
        }
        for (final group in groups) {
          final newId = 'manual_${++_manualIdCounter}';
          final piece = item.copyWith(
            baseObject: copyStudioObject(
              item.baseObject,
              id: newId,
              polygons: group,
              satinRails: null,
            ),
            bezierPath: null,
            textMeta: null,
            groupId: null,
            locked: false,
            excluded: false,
          );
          nextItems.add(piece);
          newSelectedIds.add(newId);
          piecesCreated++;
        }
      }

      _items = nextItems;
      _selectedObjectIds = newSelectedIds;
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return piecesCreated;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return 0;
    }
  }

  /// Combines 2+ unlocked selected closed-polygon items using the Rust
  /// `cavalier_contours` boolean engine (`Union`, `Difference`, `Intersect`).
  ///
  /// Returns `false` without mutating state or Undo history if fewer than 2
  /// eligible shapes are selected or the result is empty.
  Future<bool> applyBooleanOp(BooleanOpKind op) async {
    final targets = _items
        .where(
          (i) =>
              !i.excluded &&
              !i.locked &&
              _selectedObjectIds.contains(i.id) &&
              i.baseObject.polygons.any((p) => !isOpenPolygon(p)),
        )
        .toList(growable: false);
    if (targets.length < 2) return false;

    try {
      var acc = targets.first.baseObject.polygons
          .where((p) => !isOpenPolygon(p))
          .toList(growable: false);
      for (var i = 1; i < targets.length; i++) {
        final clip = targets[i].baseObject.polygons
            .where((p) => !isOpenPolygon(p))
            .toList(growable: false);
        acc = await engine.booleanPolygons(subject: acc, clip: clip, op: op);
        if (_disposed || acc.isEmpty) {
          return false;
        }
      }
      if (acc.isEmpty) return false;

      final first = targets.first;
      final firstBase = first.baseObject;
      final stitchType = firstBase.stitchType == StitchType.tatamiWithOutline
          ? StitchType.tatamiWithOutline
          : StitchType.tatamiFill;

      final mergedObj = copyStudioObject(
        firstBase,
        id: 'manual_${++_manualIdCounter}',
        isDarkOutline: false,
        stitchType: stitchType,
        polygons: acc,
        satinRails: null,
      );
      final mergedItem = StudioItem(
        baseObject: mergedObj,
        groupId: first.groupId,
      );

      final targetIds = targets.map((t) => t.id).toSet();
      final firstId = first.id;
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

      _pushUndo();
      final nextItems = <StudioItem>[];
      for (final item in _items) {
        if (item.id == firstId) {
          nextItems.add(mergedItem);
        } else if (!targetIds.contains(item.id)) {
          nextItems.add(item);
        }
      }
      _items = nextItems;
      _selectedObjectIds = {mergedObj.id};
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return true;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return false;
    }
  }

  /// Applies a multi-layer Pathfinder operation (`Divide`, `Trim`, or `Merge`)
  /// across 2+ unlocked selected closed-polygon items in Z-order.
  Future<bool> applyPathfinderOp(PathfinderOpKind op) async {
    final targets = _items
        .where(
          (i) =>
              !i.excluded &&
              !i.locked &&
              _selectedObjectIds.contains(i.id) &&
              i.baseObject.polygons.any((p) => !isOpenPolygon(p)),
        )
        .toList(growable: false);
    if (targets.length < 2) return false;

    try {
      final layers = targets
          .map(
            (t) => PathfinderLayerInput(
              colorKey: t.argb & 0x00FFFFFF,
              polygons: t.baseObject.polygons
                  .where((p) => !isOpenPolygon(p))
                  .toList(growable: false),
            ),
          )
          .toList(growable: false);
      final pieces = await engine.pathfinderPolygons(layers: layers, op: op);
      if (_disposed || pieces.isEmpty) return false;

      final targetIds = targets.map((t) => t.id).toSet();
      final firstId = targets.first.id;
      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

      _pushUndo();
      final createdItems = <StudioItem>[];
      final newSelectedIds = <String>{};
      for (final piece in pieces) {
        if (piece.polygons.isEmpty) continue;
        final srcIdx = piece.sourceIndex.clamp(0, targets.length - 1);
        final src = targets[srcIdx];
        final newId = 'manual_${++_manualIdCounter}';
        createdItems.add(
          src.copyWith(
            baseObject: copyStudioObject(
              src.baseObject,
              id: newId,
              isDarkOutline: false,
              stitchType: src.stitchType == StitchType.tatamiWithOutline
                  ? StitchType.tatamiWithOutline
                  : StitchType.tatamiFill,
              polygons: piece.polygons,
              satinRails: null,
            ),
            bezierPath: null,
            textMeta: null,
            locked: false,
            excluded: false,
          ),
        );
        newSelectedIds.add(newId);
      }
      if (createdItems.isEmpty) return false;

      final nextItems = <StudioItem>[];
      var inserted = false;
      for (final item in _items) {
        if (item.id == firstId) {
          nextItems.addAll(createdItems);
          inserted = true;
        } else if (!targetIds.contains(item.id)) {
          nextItems.add(item);
        }
      }
      if (!inserted) nextItems.addAll(createdItems);

      _items = nextItems;
      _selectedObjectIds = newSelectedIds;
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return true;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return false;
    }
  }

  /// Simplifies unlocked selected objects via Ramer–Douglas–Peucker in Rust.
  Future<({int beforeNodes, int afterNodes})> simplifySelectedObjects(
    double toleranceMm,
  ) async {
    final targets = _items
        .where(
          (i) =>
              !i.excluded &&
              !i.locked &&
              _selectedObjectIds.contains(i.id),
        )
        .toList(growable: false);
    if (targets.isEmpty) return (beforeNodes: 0, afterNodes: 0);

    var beforeNodes = 0;
    var afterNodes = 0;
    final updates = <String, StudioObject>{};

    try {
      for (final item in targets) {
        final base = item.baseObject;
        beforeNodes += objectVertexCount(base);

        final simplifiedPolys = base.polygons.isEmpty
            ? base.polygons
            : await engine.simplifyPolygons(
                polygons: base.polygons,
                toleranceMm: toleranceMm,
              );
        if (_disposed) return (beforeNodes: beforeNodes, afterNodes: beforeNodes);

        var nextRails = base.satinRails;
        if (nextRails != null) {
          final railAPolys = await engine.simplifyPolygons(
            polygons: [
              Polygon2D(
                outer: nextRails.railA,
                holes: const [],
                areaMm2: -1.0,
              ),
            ],
            toleranceMm: toleranceMm,
          );
          final railBPolys = await engine.simplifyPolygons(
            polygons: [
              Polygon2D(
                outer: nextRails.railB,
                holes: const [],
                areaMm2: -1.0,
              ),
            ],
            toleranceMm: toleranceMm,
          );
          if (_disposed) return (beforeNodes: beforeNodes, afterNodes: beforeNodes);
          nextRails = SatinRails(
            railA: railAPolys.isNotEmpty
                ? railAPolys.first.outer
                : nextRails.railA,
            railB: railBPolys.isNotEmpty
                ? railBPolys.first.outer
                : nextRails.railB,
            rungs: nextRails.rungs,
            reverseMode: nextRails.reverseMode,
          );
        }

        final updated = copyStudioObject(
          base,
          polygons: simplifiedPolys,
          satinRails: nextRails,
        );
        afterNodes += objectVertexCount(updated);
        updates[item.id] = updated;
      }

      if (afterNodes == beforeNodes) {
        return (beforeNodes: beforeNodes, afterNodes: afterNodes);
      }

      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

      _pushUndo();
      _items = _items
          .map(
            (item) => updates.containsKey(item.id)
                ? item.copyWith(
                    baseObject: updates[item.id],
                    bezierPath: null,
                  )
                : item,
          )
          .toList();
      _selectedNodeHandle = null;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: true);
      return (beforeNodes: beforeNodes, afterNodes: afterNodes);
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return (beforeNodes: beforeNodes, afterNodes: beforeNodes);
    }
  }

  // ---------------------------------------------------------------------------
  // Node Edit (`N`) Live Vertex Dragging
  // ---------------------------------------------------------------------------

  void beginNodeDrag() {
    if (_isDraggingNode) return;
    _isDraggingNode = true;
    _pushUndo();
  }

  void moveNodeVertex(
    NodeHandleRef ref,
    Point2D newDesignMm, {
    bool breakSymmetry = false,
  }) {
    final idx = _items.indexWhere((i) => i.id == ref.objectId);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return;

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final basePt = inverseTransformPoint(
      newDesignMm,
      centerX: _baseCenterX,
      centerY: _baseCenterY,
      scaleX: sx,
      scaleY: sy,
      rotationDeg: _rotationDeg,
    );

    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    final item = _items[idx];
    final base = item.baseObject;
    StudioObject updated = base;
    StudioBezierPath? updatedBezier = item.bezierPath;

    switch (ref.target) {
      case NodeHandleTarget.bezierAnchor:
      case NodeHandleTarget.bezierInHandle:
      case NodeHandleTarget.bezierOutHandle:
        final bp = item.bezierPath;
        if (bp == null ||
            ref.pointIndex < 0 ||
            ref.pointIndex >= bp.anchors.length) {
          return;
        }
        final anchor = bp.anchors[ref.pointIndex];
        final BezierAnchor nextAnchor;
        if (ref.target == NodeHandleTarget.bezierAnchor) {
          final dx = basePt.x - anchor.position.x;
          final dy = basePt.y - anchor.position.y;
          nextAnchor = BezierAnchor(
            position: basePt,
            inHandle: anchor.inHandle == null
                ? null
                : Point2D(x: anchor.inHandle!.x + dx, y: anchor.inHandle!.y + dy),
            outHandle: anchor.outHandle == null
                ? null
                : Point2D(
                    x: anchor.outHandle!.x + dx,
                    y: anchor.outHandle!.y + dy,
                  ),
            mode: anchor.mode,
          );
        } else {
          nextAnchor = updateAnchorHandle(
            anchor,
            isOutHandle: ref.target == NodeHandleTarget.bezierOutHandle,
            newHandlePos: basePt,
            breakSymmetry: breakSymmetry,
          );
        }
        final nextAnchors = List<BezierAnchor>.from(bp.anchors);
        nextAnchors[ref.pointIndex] = nextAnchor;
        updatedBezier = bp.copyWith(anchors: nextAnchors);
        final flattened = flattenBezierPath(updatedBezier, toleranceMm: 0.08);
        if (updatedBezier.closed && flattened.length < 3) return;
        if (!updatedBezier.closed && flattened.length < 2) return;
        final nextArea =
            updatedBezier.closed ? computeRingAreaMm2(flattened) : -1.0;
        updated = copyStudioObject(
          base,
          polygons: [
            Polygon2D(outer: flattened, holes: const [], areaMm2: nextArea),
          ],
        );
      case NodeHandleTarget.outer:
        if (ref.polygonIndex < 0 || ref.polygonIndex >= base.polygons.length) {
          return;
        }
        final poly = base.polygons[ref.polygonIndex];
        if (ref.pointIndex < 0 || ref.pointIndex >= poly.outer.length) return;
        final nextOuter = List<Point2D>.from(poly.outer);
        nextOuter[ref.pointIndex] = basePt;
        final nextArea = poly.areaMm2 < 0
            ? poly.areaMm2
            : math.max(0.0, computeRingAreaMm2(nextOuter));
        final nextPolys = List<Polygon2D>.from(base.polygons);
        nextPolys[ref.polygonIndex] = Polygon2D(
          outer: nextOuter,
          holes: poly.holes,
          areaMm2: nextArea,
        );
        updated = copyStudioObject(base, polygons: nextPolys);
      case NodeHandleTarget.hole:
        if (ref.polygonIndex < 0 || ref.polygonIndex >= base.polygons.length) {
          return;
        }
        final poly = base.polygons[ref.polygonIndex];
        if (ref.holeIndex < 0 || ref.holeIndex >= poly.holes.length) return;
        final hole = poly.holes[ref.holeIndex];
        if (ref.pointIndex < 0 || ref.pointIndex >= hole.points.length) return;
        final nextPts = List<Point2D>.from(hole.points);
        nextPts[ref.pointIndex] = basePt;
        final nextHoles = List<Ring2D>.from(poly.holes);
        nextHoles[ref.holeIndex] = Ring2D(points: nextPts);
        final nextPolys = List<Polygon2D>.from(base.polygons);
        nextPolys[ref.polygonIndex] = Polygon2D(
          outer: poly.outer,
          holes: nextHoles,
          areaMm2: poly.areaMm2,
        );
        updated = copyStudioObject(base, polygons: nextPolys);
      case NodeHandleTarget.railA:
        final sr = base.satinRails;
        if (sr == null || ref.pointIndex < 0 || ref.pointIndex >= sr.railA.length) {
          return;
        }
        final nextRail = List<Point2D>.from(sr.railA);
        nextRail[ref.pointIndex] = basePt;
        updated = copyStudioObject(
          base,
          satinRails: SatinRails(
            railA: nextRail,
            railB: sr.railB,
            rungs: sr.rungs,
            reverseMode: sr.reverseMode,
          ),
        );
      case NodeHandleTarget.railB:
        final sr = base.satinRails;
        if (sr == null || ref.pointIndex < 0 || ref.pointIndex >= sr.railB.length) {
          return;
        }
        final nextRail = List<Point2D>.from(sr.railB);
        nextRail[ref.pointIndex] = basePt;
        updated = copyStudioObject(
          base,
          satinRails: SatinRails(
            railA: sr.railA,
            railB: nextRail,
            rungs: sr.rungs,
            reverseMode: sr.reverseMode,
          ),
        );
    }

    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(
      baseObject: updated,
      bezierPath: updatedBezier,
    );
    _items = nextItems;
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _scheduleRegenerate(immediate: false);
  }

  void selectNodeHandle(NodeHandleRef? ref) {
    if (_selectedNodeHandle == ref) return;
    _selectedNodeHandle = ref;
    _safeNotify();
  }

  /// Returns `true` when [ref] points to an existing unlocked vertex whose
  /// ring/rail will still meet its minimum vertex count after removal
  /// (3 for closed rings, 2 for open paths and satin rails).
  bool canDeleteNodeVertex(NodeHandleRef ref) {
    final idx = _items.indexWhere((i) => i.id == ref.objectId);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return false;
    final base = _items[idx].baseObject;

    switch (ref.target) {
      case NodeHandleTarget.bezierAnchor:
        final bp = _items[idx].bezierPath;
        if (bp == null ||
            ref.pointIndex < 0 ||
            ref.pointIndex >= bp.anchors.length) {
          return false;
        }
        return bp.anchors.length > (bp.closed ? 3 : 2);
      case NodeHandleTarget.bezierInHandle:
      case NodeHandleTarget.bezierOutHandle:
        return false;
      case NodeHandleTarget.outer:
        if (ref.polygonIndex < 0 || ref.polygonIndex >= base.polygons.length) {
          return false;
        }
        final poly = base.polygons[ref.polygonIndex];
        if (ref.pointIndex < 0 || ref.pointIndex >= poly.outer.length) {
          return false;
        }
        final minVerts = isOpenPolygon(poly) ? 2 : 3;
        return poly.outer.length > minVerts;
      case NodeHandleTarget.hole:
        if (ref.polygonIndex < 0 || ref.polygonIndex >= base.polygons.length) {
          return false;
        }
        final poly = base.polygons[ref.polygonIndex];
        if (ref.holeIndex < 0 || ref.holeIndex >= poly.holes.length) {
          return false;
        }
        final hole = poly.holes[ref.holeIndex];
        if (ref.pointIndex < 0 || ref.pointIndex >= hole.points.length) {
          return false;
        }
        return hole.points.length > 3;
      case NodeHandleTarget.railA:
        final sr = base.satinRails;
        if (sr == null ||
            ref.pointIndex < 0 ||
            ref.pointIndex >= sr.railA.length) {
          return false;
        }
        return sr.railA.length > 2;
      case NodeHandleTarget.railB:
        final sr = base.satinRails;
        if (sr == null ||
            ref.pointIndex < 0 ||
            ref.pointIndex >= sr.railB.length) {
          return false;
        }
        return sr.railB.length > 2;
    }
  }

  /// Deletes a single vertex referenced by [ref], preserving Undo/Redo history
  /// and hoop alignment, then regenerates stitches immediately.
  bool deleteNodeVertex(NodeHandleRef ref) {
    if (!canDeleteNodeVertex(ref)) return false;
    final idx = _items.indexWhere((i) => i.id == ref.objectId);
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _pushUndo();
    final item = _items[idx];
    final base = item.baseObject;
    StudioObject updated = base;
    StudioBezierPath? updatedBezier = item.bezierPath;

    switch (ref.target) {
      case NodeHandleTarget.bezierAnchor:
        final bp = item.bezierPath!;
        final nextAnchors = List<BezierAnchor>.from(bp.anchors)
          ..removeAt(ref.pointIndex);
        updatedBezier = bp.copyWith(anchors: nextAnchors);
        final flattened = flattenBezierPath(updatedBezier, toleranceMm: 0.08);
        final nextArea =
            updatedBezier.closed ? computeRingAreaMm2(flattened) : -1.0;
        updated = copyStudioObject(
          base,
          polygons: [
            Polygon2D(outer: flattened, holes: const [], areaMm2: nextArea),
          ],
        );
      case NodeHandleTarget.bezierInHandle:
      case NodeHandleTarget.bezierOutHandle:
        return false;
      case NodeHandleTarget.outer:
        final poly = base.polygons[ref.polygonIndex];
        final nextOuter = List<Point2D>.from(poly.outer)
          ..removeAt(ref.pointIndex);
        final holesArea = poly.holes.fold<double>(
          0.0,
          (sum, h) => sum + computeRingAreaMm2(h.points),
        );
        final nextArea = poly.areaMm2 < 0
            ? poly.areaMm2
            : math.max(0.0, computeRingAreaMm2(nextOuter) - holesArea);
        final nextPolys = List<Polygon2D>.from(base.polygons);
        nextPolys[ref.polygonIndex] = Polygon2D(
          outer: nextOuter,
          holes: poly.holes,
          areaMm2: nextArea,
        );
        updated = copyStudioObject(base, polygons: nextPolys);
      case NodeHandleTarget.hole:
        final poly = base.polygons[ref.polygonIndex];
        final hole = poly.holes[ref.holeIndex];
        final nextPts = List<Point2D>.from(hole.points)
          ..removeAt(ref.pointIndex);
        final nextHoles = List<Ring2D>.from(poly.holes);
        nextHoles[ref.holeIndex] = Ring2D(points: nextPts);
        final holesArea = nextHoles.fold<double>(
          0.0,
          (sum, h) => sum + computeRingAreaMm2(h.points),
        );
        final nextArea = poly.areaMm2 < 0
            ? poly.areaMm2
            : math.max(0.0, computeRingAreaMm2(poly.outer) - holesArea);
        final nextPolys = List<Polygon2D>.from(base.polygons);
        nextPolys[ref.polygonIndex] = Polygon2D(
          outer: poly.outer,
          holes: nextHoles,
          areaMm2: nextArea,
        );
        updated = copyStudioObject(base, polygons: nextPolys);
      case NodeHandleTarget.railA:
        final sr = base.satinRails!;
        final nextRail = List<Point2D>.from(sr.railA)..removeAt(ref.pointIndex);
        updated = copyStudioObject(
          base,
          satinRails: SatinRails(
            railA: nextRail,
            railB: sr.railB,
            rungs: sr.rungs,
            reverseMode: sr.reverseMode,
          ),
        );
      case NodeHandleTarget.railB:
        final sr = base.satinRails!;
        final nextRail = List<Point2D>.from(sr.railB)..removeAt(ref.pointIndex);
        updated = copyStudioObject(
          base,
          satinRails: SatinRails(
            railA: sr.railA,
            railB: nextRail,
            rungs: sr.rungs,
            reverseMode: sr.reverseMode,
          ),
        );
    }

    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(
      baseObject: updated,
      bezierPath: updatedBezier,
    );
    _items = nextItems;
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Inserts a new vertex on the targeted edge segment at its exact projected
  /// design-mm coordinate, preserving Undo/Redo history and hoop alignment,
  /// then selects the new vertex and regenerates stitches immediately.
  NodeHandleRef? insertNodeVertex(SegmentInsertTarget target) {
    final idx = _items.indexWhere((i) => i.id == target.objectId);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return null;

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final basePt = inverseTransformPoint(
      target.projectedDesignMm,
      centerX: _baseCenterX,
      centerY: _baseCenterY,
      scaleX: sx,
      scaleY: sy,
      rotationDeg: _rotationDeg,
    );

    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    final item = _items[idx];
    final base = item.baseObject;
    StudioObject updated = base;
    int insertedIdx;

    switch (target.target) {
      case NodeHandleTarget.bezierAnchor:
      case NodeHandleTarget.bezierInHandle:
      case NodeHandleTarget.bezierOutHandle:
        return null;
      case NodeHandleTarget.outer:
        if (target.polygonIndex < 0 ||
            target.polygonIndex >= base.polygons.length) {
          return null;
        }
        final poly = base.polygons[target.polygonIndex];
        if (poly.outer.length < 2) return null;
        insertedIdx = target.insertIndex.clamp(0, poly.outer.length);
        final nextOuter = List<Point2D>.from(poly.outer)
          ..insert(insertedIdx, basePt);
        final holesArea = poly.holes.fold<double>(
          0.0,
          (sum, h) => sum + computeRingAreaMm2(h.points),
        );
        final nextArea = poly.areaMm2 < 0
            ? poly.areaMm2
            : math.max(0.0, computeRingAreaMm2(nextOuter) - holesArea);
        final nextPolys = List<Polygon2D>.from(base.polygons);
        nextPolys[target.polygonIndex] = Polygon2D(
          outer: nextOuter,
          holes: poly.holes,
          areaMm2: nextArea,
        );
        updated = copyStudioObject(base, polygons: nextPolys);
      case NodeHandleTarget.hole:
        if (target.polygonIndex < 0 ||
            target.polygonIndex >= base.polygons.length) {
          return null;
        }
        final poly = base.polygons[target.polygonIndex];
        if (target.holeIndex < 0 || target.holeIndex >= poly.holes.length) {
          return null;
        }
        final hole = poly.holes[target.holeIndex];
        if (hole.points.length < 2) return null;
        insertedIdx = target.insertIndex.clamp(0, hole.points.length);
        final nextPts = List<Point2D>.from(hole.points)
          ..insert(insertedIdx, basePt);
        final nextHoles = List<Ring2D>.from(poly.holes);
        nextHoles[target.holeIndex] = Ring2D(points: nextPts);
        final holesArea = nextHoles.fold<double>(
          0.0,
          (sum, h) => sum + computeRingAreaMm2(h.points),
        );
        final nextArea = poly.areaMm2 < 0
            ? poly.areaMm2
            : math.max(0.0, computeRingAreaMm2(poly.outer) - holesArea);
        final nextPolys = List<Polygon2D>.from(base.polygons);
        nextPolys[target.polygonIndex] = Polygon2D(
          outer: poly.outer,
          holes: nextHoles,
          areaMm2: nextArea,
        );
        updated = copyStudioObject(base, polygons: nextPolys);
      case NodeHandleTarget.railA:
        final sr = base.satinRails;
        if (sr == null || sr.railA.length < 2) return null;
        insertedIdx = target.insertIndex.clamp(0, sr.railA.length);
        final nextRail = List<Point2D>.from(sr.railA)
          ..insert(insertedIdx, basePt);
        updated = copyStudioObject(
          base,
          satinRails: SatinRails(
            railA: nextRail,
            railB: sr.railB,
            rungs: sr.rungs,
            reverseMode: sr.reverseMode,
          ),
        );
      case NodeHandleTarget.railB:
        final sr = base.satinRails;
        if (sr == null || sr.railB.length < 2) return null;
        insertedIdx = target.insertIndex.clamp(0, sr.railB.length);
        final nextRail = List<Point2D>.from(sr.railB)
          ..insert(insertedIdx, basePt);
        updated = copyStudioObject(
          base,
          satinRails: SatinRails(
            railA: sr.railA,
            railB: nextRail,
            rungs: sr.rungs,
            reverseMode: sr.reverseMode,
          ),
        );
    }

    _pushUndo();
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(baseObject: updated);
    _items = nextItems;
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);

    final newRef = NodeHandleRef(
      objectId: target.objectId,
      target: target.target,
      polygonIndex: target.polygonIndex,
      holeIndex: target.holeIndex,
      pointIndex: insertedIdx,
    );
    _selectedNodeHandle = newRef;
    _scheduleRegenerate(immediate: true);
    return newRef;
  }

  /// Deletes the currently selected node vertex in Node Edit mode (`N`).
  bool deleteSelectedNodeVertex() {
    final ref = _selectedNodeHandle;
    if (ref == null) return false;
    return deleteNodeVertex(ref);
  }

  /// Returns `true` when the currently selected node can break/split its path.
  bool canBreakSelectedNode() {
    final ref = _selectedNodeHandle;
    if (ref == null) return false;
    final idx = _items.indexWhere((i) => i.id == ref.objectId);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return false;
    final item = _items[idx];
    if (ref.target == NodeHandleTarget.bezierAnchor) {
      final bp = item.bezierPath;
      if (bp == null || ref.pointIndex < 0 || ref.pointIndex >= bp.anchors.length) {
        return false;
      }
      return bp.closed
          ? bp.anchors.length >= 3
          : (ref.pointIndex > 0 && ref.pointIndex < bp.anchors.length - 1);
    }
    if (ref.target == NodeHandleTarget.outer) {
      if (ref.polygonIndex < 0 || ref.polygonIndex >= item.baseObject.polygons.length) {
        return false;
      }
      final poly = item.baseObject.polygons[ref.polygonIndex];
      final open = isOpenPolygon(poly);
      if (ref.pointIndex < 0 || ref.pointIndex >= poly.outer.length) return false;
      return open
          ? (ref.pointIndex > 0 && ref.pointIndex < poly.outer.length - 1)
          : poly.outer.length >= 3;
    }
    return false;
  }

  /// Breaks a closed path open at the selected node, or splits an open path
  /// into two open objects at the selected interior node.
  bool breakPathAtSelectedNode() {
    if (!canBreakSelectedNode()) return false;
    final ref = _selectedNodeHandle!;
    final idx = _items.indexWhere((i) => i.id == ref.objectId);
    final item = _items[idx];
    final strokeW = item.strokeWidthMm > 0 ? item.strokeWidthMm : 0.8;
    final strokeIdx = item.strokeColorIndex ?? item.brotherIndex;

    _pushUndo();
    final nextItems = <StudioItem>[];
    final newSelectedIds = <String>{};

    for (var i = 0; i < _items.length; i++) {
      if (i != idx) {
        nextItems.add(_items[i]);
        continue;
      }

      if (ref.target == NodeHandleTarget.bezierAnchor) {
        final bp = item.bezierPath!;
        final k = ref.pointIndex;
        if (bp.closed) {
          final rotated = [
            ...bp.anchors.sublist(k),
            ...bp.anchors.sublist(0, k),
            bp.anchors[k],
          ];
          final nextBp = StudioBezierPath(anchors: rotated, closed: false);
          final flat = flattenBezierPath(nextBp, toleranceMm: 0.08);
          nextItems.add(
            item.copyWith(
              bezierPath: nextBp,
              rectMeta: null,
              hasFill: false,
              strokeColorIndex: strokeIdx,
              strokeWidthMm: strokeW,
              baseObject: copyStudioObject(
                item.baseObject,
                stitchType: StitchType.runningStitch,
                polygons: [Polygon2D(outer: flat, holes: const [], areaMm2: -1.0)],
                hasFill: false,
                strokeColorIndex: strokeIdx,
                strokeWidthMm: strokeW,
              ),
            ),
          );
          newSelectedIds.add(item.id);
        } else {
          final a1 = bp.anchors.sublist(0, k + 1);
          final a2 = bp.anchors.sublist(k);
          for (final anchors in [a1, a2]) {
            final nextBp = StudioBezierPath(anchors: anchors, closed: false);
            final flat = flattenBezierPath(nextBp, toleranceMm: 0.08);
            final newId = 'manual_${++_manualIdCounter}';
            nextItems.add(
              item.copyWith(
                bezierPath: nextBp,
                rectMeta: null,
                hasFill: false,
                strokeColorIndex: strokeIdx,
                strokeWidthMm: strokeW,
                baseObject: copyStudioObject(
                  item.baseObject,
                  id: newId,
                  stitchType: StitchType.runningStitch,
                  polygons: [Polygon2D(outer: flat, holes: const [], areaMm2: -1.0)],
                  hasFill: false,
                  strokeColorIndex: strokeIdx,
                  strokeWidthMm: strokeW,
                ),
              ),
            );
            newSelectedIds.add(newId);
          }
        }
      } else {
        final poly = item.baseObject.polygons[ref.polygonIndex];
        final k = ref.pointIndex;
        if (!isOpenPolygon(poly)) {
          final rotated = [
            ...poly.outer.sublist(k),
            ...poly.outer.sublist(0, k),
            poly.outer[k],
          ];
          nextItems.add(
            item.copyWith(
              bezierPath: null,
              rectMeta: null,
              hasFill: false,
              strokeColorIndex: strokeIdx,
              strokeWidthMm: strokeW,
              baseObject: copyStudioObject(
                item.baseObject,
                stitchType: StitchType.runningStitch,
                polygons: [Polygon2D(outer: rotated, holes: const [], areaMm2: -1.0)],
                hasFill: false,
                strokeColorIndex: strokeIdx,
                strokeWidthMm: strokeW,
              ),
            ),
          );
          newSelectedIds.add(item.id);
        } else {
          final p1 = poly.outer.sublist(0, k + 1);
          final p2 = poly.outer.sublist(k);
          for (final piece in [p1, p2]) {
            final newId = 'manual_${++_manualIdCounter}';
            nextItems.add(
              item.copyWith(
                bezierPath: null,
                rectMeta: null,
                hasFill: false,
                strokeColorIndex: strokeIdx,
                strokeWidthMm: strokeW,
                baseObject: copyStudioObject(
                  item.baseObject,
                  id: newId,
                  stitchType: StitchType.runningStitch,
                  polygons: [Polygon2D(outer: piece, holes: const [], areaMm2: -1.0)],
                  hasFill: false,
                  strokeColorIndex: strokeIdx,
                  strokeWidthMm: strokeW,
                ),
              ),
            );
            newSelectedIds.add(newId);
          }
        }
      }
    }

    _items = nextItems;
    _selectedObjectIds = newSelectedIds;
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Returns `true` when 1 unlocked open path can be closed, or 2 unlocked
  /// open paths can be joined at their closest endpoints.
  bool get canJoinNodes {
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.length == 1) {
      final item = unlocked.first;
      if (item.bezierPath != null) {
        return !item.bezierPath!.closed && item.bezierPath!.anchors.length >= 2;
      }
      return item.baseObject.polygons.length == 1 &&
          isOpenPolygon(item.baseObject.polygons.first) &&
          item.baseObject.polygons.first.outer.length >= 3;
    }
    if (unlocked.length == 2) {
      bool isOpenItem(StudioItem it) =>
          (it.bezierPath != null &&
              !it.bezierPath!.closed &&
              it.bezierPath!.anchors.length >= 2) ||
          (it.baseObject.polygons.length == 1 &&
              isOpenPolygon(it.baseObject.polygons.first) &&
              it.baseObject.polygons.first.outer.length >= 2);
      return isOpenItem(unlocked[0]) && isOpenItem(unlocked[1]);
    }
    return false;
  }

  /// Closes a single selected open path, or joins two selected open paths at
  /// their closest endpoints (`Ctrl+J`).
  bool joinSelectedPathsOrEndpoints() {
    if (!canJoinNodes) return false;
    final unlocked = selectedItems.where((i) => !i.locked).toList();

    if (unlocked.length == 1) {
      final item = unlocked.first;
      _pushUndo();
      if (item.bezierPath != null) {
        final closedBp = item.bezierPath!.copyWith(closed: true);
        final flat = flattenBezierPath(closedBp, toleranceMm: 0.08);
        final area = math.max(0.05, computeRingAreaMm2(flat));
        _items = _items.map((it) {
          if (it.id != item.id) return it;
          return it.copyWith(
            bezierPath: closedBp,
            rectMeta: null,
            hasFill: true,
            baseObject: copyStudioObject(
              it.baseObject,
              stitchType: StitchType.tatamiFill,
              polygons: [Polygon2D(outer: flat, holes: const [], areaMm2: area)],
              hasFill: true,
            ),
          );
        }).toList();
      } else {
        final pts = item.baseObject.polygons.first.outer;
        final area = math.max(0.05, computeRingAreaMm2(pts));
        _items = _items.map((it) {
          if (it.id != item.id) return it;
          return it.copyWith(
            rectMeta: null,
            hasFill: true,
            baseObject: copyStudioObject(
              it.baseObject,
              stitchType: StitchType.tatamiFill,
              polygons: [Polygon2D(outer: pts, holes: const [], areaMm2: area)],
              hasFill: true,
            ),
          );
        }).toList();
      }
      _selectedNodeHandle = null;
      _scheduleRegenerate(immediate: true);
      return true;
    }

    // Two open paths: orient & join at closest endpoint pair.
    final a = unlocked[0];
    final b = unlocked[1];
    double d2(Point2D p, Point2D q) =>
        (p.x - q.x) * (p.x - q.x) + (p.y - q.y) * (p.y - q.y);

    final bothBezier = a.bezierPath != null && b.bezierPath != null;
    final aStart = bothBezier
        ? a.bezierPath!.anchors.first.position
        : a.baseObject.polygons.first.outer.first;
    final aEnd = bothBezier
        ? a.bezierPath!.anchors.last.position
        : a.baseObject.polygons.first.outer.last;
    final bStart = bothBezier
        ? b.bezierPath!.anchors.first.position
        : b.baseObject.polygons.first.outer.first;
    final bEnd = bothBezier
        ? b.bezierPath!.anchors.last.position
        : b.baseObject.polygons.first.outer.last;

    // 0: A.end -> B.start, 1: A.end -> B.end, 2: A.start -> B.start, 3: A.start -> B.end
    final dists = [
      d2(aEnd, bStart),
      d2(aEnd, bEnd),
      d2(aStart, bStart),
      d2(aStart, bEnd),
    ];
    var best = 0;
    for (var i = 1; i < 4; i++) {
      if (dists[i] < dists[best]) best = i;
    }

    final reverseA = best == 2 || best == 3;
    final reverseB = best == 1 || best == 3;

    _pushUndo();
    StudioItem joined;
    if (bothBezier) {
      BezierAnchor flipA(BezierAnchor an) => BezierAnchor(
            position: an.position,
            inHandle: an.outHandle,
            outHandle: an.inHandle,
            mode: an.mode,
          );
      final listA = reverseA
          ? a.bezierPath!.anchors.reversed.map(flipA).toList()
          : List<BezierAnchor>.from(a.bezierPath!.anchors);
      final listB = reverseB
          ? b.bezierPath!.anchors.reversed.map(flipA).toList()
          : List<BezierAnchor>.from(b.bezierPath!.anchors);
      if (d2(listA.last.position, listB.first.position) < 1e-4) {
        listB.removeAt(0);
      }
      final mergedBp = StudioBezierPath(
        anchors: [...listA, ...listB],
        closed: false,
      );
      final flat = flattenBezierPath(mergedBp, toleranceMm: 0.08);
      joined = a.copyWith(
        bezierPath: mergedBp,
        rectMeta: null,
        baseObject: copyStudioObject(
          a.baseObject,
          polygons: [Polygon2D(outer: flat, holes: const [], areaMm2: -1.0)],
        ),
      );
    } else {
      final listA = reverseA
          ? a.baseObject.polygons.first.outer.reversed.toList()
          : List<Point2D>.from(a.baseObject.polygons.first.outer);
      final listB = reverseB
          ? b.baseObject.polygons.first.outer.reversed.toList()
          : List<Point2D>.from(b.baseObject.polygons.first.outer);
      if (d2(listA.last, listB.first) < 1e-4) {
        listB.removeAt(0);
      }
      joined = a.copyWith(
        bezierPath: null,
        rectMeta: null,
        baseObject: copyStudioObject(
          a.baseObject,
          polygons: [
            Polygon2D(outer: [...listA, ...listB], holes: const [], areaMm2: -1.0),
          ],
        ),
      );
    }

    final nextItems = <StudioItem>[];
    for (final it in _items) {
      if (it.id == a.id) {
        nextItems.add(joined);
      } else if (it.id != b.id) {
        nextItems.add(it);
      }
    }
    _items = nextItems;
    _selectedObjectIds = {joined.id};
    _selectedNodeHandle = null;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  void endNodeDrag() {
    if (!_isDraggingNode) return;
    _isDraggingNode = false;
    _scheduleRegenerate(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // Slow Redraw / Stitch-Out Simulator
  // ---------------------------------------------------------------------------

  void setSimulatorVisible(bool visible) {
    if (_simulatorVisible == visible) return;
    _simulatorVisible = visible;
    if (!visible) {
      _simulatorPlaying = false;
    } else if (simulatorStitchNotifier.value >
        _simulatorTimeline.totalStitches) {
      simulatorStitchNotifier.value = _simulatorTimeline.totalStitches;
    }
    _safeNotify();
  }

  void toggleSimulator() => setSimulatorVisible(!_simulatorVisible);

  void setSimulatorPlaying(bool playing) {
    if (playing) {
      if (_simulatorTimeline.totalStitches == 0) return;
      if (simulatorStitchNotifier.value >= _simulatorTimeline.totalStitches) {
        simulatorStitchNotifier.value = 0;
      }
      _simulatorVisible = true;
    }
    if (_simulatorPlaying == playing) return;
    _simulatorPlaying = playing;
    _safeNotify();
  }

  void toggleSimulatorPlayback() => setSimulatorPlaying(!_simulatorPlaying);

  void setSimulatorSpeed(double speed) {
    final clamped = speed.clamp(1.0, 50.0);
    if ((clamped - _simulatorSpeed).abs() < 1e-4) return;
    _simulatorSpeed = clamped;
    _safeNotify();
  }

  void setSimulatorStitchIndex(int index, {bool pausePlayback = false}) {
    final clamped = index.clamp(0, _simulatorTimeline.totalStitches);
    simulatorStitchNotifier.value = clamped;
    if (pausePlayback && _simulatorPlaying) {
      _simulatorPlaying = false;
      _safeNotify();
    }
  }

  void advanceSimulatorByStitches(int delta) {
    if (delta <= 0 || _simulatorTimeline.totalStitches == 0) return;
    final next = simulatorStitchNotifier.value + delta;
    if (next >= _simulatorTimeline.totalStitches) {
      simulatorStitchNotifier.value = _simulatorTimeline.totalStitches;
      if (_simulatorPlaying) {
        _simulatorPlaying = false;
        _safeNotify();
      }
    } else {
      simulatorStitchNotifier.value = next;
    }
  }

  void resetSimulator() {
    simulatorStitchNotifier.value = 0;
    if (_simulatorPlaying) {
      _simulatorPlaying = false;
    }
    _safeNotify();
  }

  void setLightFabric(bool value) {
    if (_lightFabric == value) return;
    _lightFabric = value;
    _safeNotify();
  }

  void toggleLightFabric() => setLightFabric(!_lightFabric);
  void toggleTrueView() {
    _trueView = !_trueView;
    _safeNotify();
  }

  void toggleVectors() {
    _showVectors = !_showVectors;
    _safeNotify();
  }

  void toggleNeedleDrops() {
    _showNeedleDrops = !_showNeedleDrops;
    _safeNotify();
  }

  void toggleJumps() {
    _showJumps = !_showJumps;
    _safeNotify();
  }

  void toggleGrid() {
    _showGrid = !_showGrid;
    _safeNotify();
  }

  void toggleRulers() {
    _showRulers = !_showRulers;
    _safeNotify();
  }

  void toggleHoop() {
    _showHoop = !_showHoop;
    _safeNotify();
  }

  void setSnapToGrid(bool enabled) {
    if (_snapToGrid == enabled) return;
    _snapToGrid = enabled;
    _safeNotify();
  }

  void toggleSnapToGrid() => setSnapToGrid(!_snapToGrid);

  void setSnapToPoints(bool enabled) {
    if (_snapToPoints == enabled) return;
    _snapToPoints = enabled;
    _safeNotify();
  }

  void toggleSnapToPoints() => setSnapToPoints(!_snapToPoints);

  void setGridSpacingMm(double spacingMm) {
    final normalized = normalizeGridSpacingMm(spacingMm);
    if ((normalized - _gridSpacingMm).abs() < 1e-6) return;
    _gridSpacingMm = normalized;
    _safeNotify();
  }

  void setSmartGuidesEnabled(bool enabled) {
    if (_smartGuidesEnabled == enabled) return;
    _smartGuidesEnabled = enabled;
    _safeNotify();
  }

  void toggleSmartGuides() => setSmartGuidesEnabled(!_smartGuidesEnabled);

  /// Returns the group identifier for active item [id], or `null` if ungrouped.
  String? groupIdFor(String id) {
    for (final item in _items) {
      if (!item.excluded && item.id == id) return item.groupId;
    }
    return null;
  }

  Set<String> _expandedActiveIdsForSelection(Set<String> seedIds) {
    if (seedIds.isEmpty) return const {};
    final groupIds = <String>{};
    for (final item in _items) {
      if (!item.excluded &&
          seedIds.contains(item.id) &&
          item.groupId != null) {
        groupIds.add(item.groupId!);
      }
    }
    if (groupIds.isEmpty) {
      return _items
          .where((i) => !i.excluded && seedIds.contains(i.id))
          .map((i) => i.id)
          .toSet();
    }
    return _items
        .where(
          (i) =>
              !i.excluded &&
              (seedIds.contains(i.id) ||
                  (i.groupId != null && groupIds.contains(i.groupId))),
        )
        .map((i) => i.id)
        .toSet();
  }

  /// Expands the current selection to include all active siblings sharing a
  /// non-null `groupId` with any selected item.
  void expandSelectionToGroups() {
    final expanded = _expandedActiveIdsForSelection(_selectedObjectIds);
    if (expanded.length == _selectedObjectIds.length &&
        expanded.every(_selectedObjectIds.contains)) {
      return;
    }
    _selectedObjectIds = expanded;
    _safeNotify();
  }

  Set<String> _unlockedTranslateTargetIds() {
    final expanded = _expandedActiveIdsForSelection(_selectedObjectIds);
    return _items
        .where((i) => !i.excluded && !i.locked && expanded.contains(i.id))
        .map((i) => i.id)
        .toSet();
  }

  /// Begins translating the unlocked selected objects (and any grouped
  /// siblings) independently of the rest of the design (recording one Undo
  /// snapshot, capturing the drag-start bounding-box center in hoop-mm space
  /// for exact origin snapping, and cancelling any in-flight stitch
  /// regeneration so mid-drag state stays crisp).
  void beginObjectTranslate() {
    if (_isTranslatingObjects) return;
    final targetIds = _unlockedTranslateTargetIds();
    if (targetIds.isEmpty) return;
    _debounceTimer?.cancel();
    _genNonce++;
    _isBusy = false;
    _isTranslatingObjects = true;
    _translateAccumBaseDx = 0.0;
    _translateAccumBaseDy = 0.0;

    final targets = _transformedActiveObjects
        .where((o) => targetIds.contains(o.id))
        .toList(growable: false);
    if (targets.isNotEmpty) {
      final tb = computeObjectsBounds(targets);
      final designCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final designCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      final targetCx = (tb.minX + tb.maxX) * 0.5;
      final targetCy = (tb.minY + tb.maxY) * 0.5;
      _translateDragOriginCenterHoopMm = Point2D(
        x: targetCx - designCx + _offsetXMm,
        y: targetCy - designCy + _offsetYMm,
      );
    } else {
      _translateDragOriginCenterHoopMm = null;
    }

    _pushUndo();
  }

  /// Translates unlocked selected objects (and any grouped siblings) by
  /// `(dxDesignMm, dyDesignMm)` in design-mm space while preserving unselected
  /// objects' hoop coordinates.
  void updateObjectTranslate(double dxDesignMm, double dyDesignMm) {
    if (dxDesignMm.abs() < 1e-9 && dyDesignMm.abs() < 1e-9) return;
    final unlockedIds = _unlockedTranslateTargetIds();
    if (unlockedIds.isEmpty) return;

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final rad = -_rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final safeSx = sx.abs() < 1e-6 ? 1.0 : sx;
    final safeSy = sy.abs() < 1e-6 ? 1.0 : sy;
    final baseDx = (dxDesignMm * cosA - dyDesignMm * sinA) / safeSx;
    final baseDy = (dxDesignMm * sinA + dyDesignMm * cosA) / safeSy;
    _translateAccumBaseDx += baseDx;
    _translateAccumBaseDy += baseDy;

    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _items = _items.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: translateStudioObject(item.baseObject, baseDx, baseDy),
        bezierPath: item.bezierPath == null
            ? null
            : translateBezierPath(item.bezierPath!, baseDx, baseDy),
        textMeta: item.textMeta?.translate(baseDx, baseDy),
        rectMeta: item.rectMeta?.translate(baseDx, baseDy),
      );
    }).toList();

    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _safeNotify();
  }

  /// Finishes per-object translation and regenerates stitches immediately.
  void endObjectTranslate() {
    if (!_isTranslatingObjects) return;
    _isTranslatingObjects = false;
    _translateDragOriginCenterHoopMm = null;
    if (_translateAccumBaseDx.abs() > 1e-3 ||
        _translateAccumBaseDy.abs() > 1e-3) {
      _lastTransform = LastTransformRecord(
        kind: LastTransformKind.translate,
        dx: _translateAccumBaseDx,
        dy: _translateAccumBaseDy,
      );
    }
    _translateAccumBaseDx = 0.0;
    _translateAccumBaseDy = 0.0;
    _scheduleRegenerate(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // Selection
  // ---------------------------------------------------------------------------

  void selectObject(
    String? id, {
    bool additive = false,
    bool expandGroup = false,
  }) {
    if (id == null) {
      if (_selectedObjectIds.isEmpty && _selectedNodeHandle == null) return;
      _selectedObjectIds = const {};
      _selectedNodeHandle = null;
      _safeNotify();
      return;
    }

    final targetIds = expandGroup
        ? _expandedActiveIdsForSelection({id})
        : <String>{id};
    if (targetIds.isEmpty) return;

    if (additive) {
      final next = Set<String>.from(_selectedObjectIds);
      final allPresent = targetIds.every(next.contains);
      if (allPresent) {
        next.removeAll(targetIds);
      } else {
        next.addAll(targetIds);
      }
      _selectedObjectIds = next;
    } else {
      _selectedObjectIds = targetIds;
    }
    if (_selectedNodeHandle != null &&
        !_selectedObjectIds.contains(_selectedNodeHandle!.objectId)) {
      _selectedNodeHandle = null;
    }
    _safeNotify();
  }

  void selectObjects(Set<String> ids, {bool additive = false}) {
    final valid = ids
        .where((id) => _items.any((i) => i.id == id && !i.excluded))
        .toSet();
    _selectedObjectIds =
        additive ? {..._selectedObjectIds, ...valid} : valid;
    if (_selectedNodeHandle != null &&
        !_selectedObjectIds.contains(_selectedNodeHandle!.objectId)) {
      _selectedNodeHandle = null;
    }
    _safeNotify();
  }

  void clearSelection() {
    if (_selectedObjectIds.isEmpty && _selectedNodeHandle == null) return;
    _selectedObjectIds = const {};
    _selectedNodeHandle = null;
    _safeNotify();
  }

  void selectAllActiveObjects() {
    final ids = activeItems.map((i) => i.id).toSet();
    if (ids.isEmpty) return;
    if (ids.length == _selectedObjectIds.length &&
        ids.every(_selectedObjectIds.contains)) {
      return;
    }
    _selectedObjectIds = ids;
    _selectedNodeHandle = null;
    _safeNotify();
  }

  /// Selects all active objects sharing the same thread color (brand + code,
  /// or Brother index + RGB) with any currently selected object.
  int selectSameColor() {
    final sel = selectedItems;
    if (sel.isEmpty) return 0;
    final matchKeys = sel
        .map((i) => (i.threadBrand, i.effectiveThreadCode))
        .toSet();
    final brotherFallbackKeys = sel
        .where((i) => i.threadBrand == ThreadBrand.brother)
        .map((i) => (i.brotherIndex, i.colorR, i.colorG, i.colorB))
        .toSet();
    final matched = <String>{};
    for (final item in activeItems) {
      final key = (item.threadBrand, item.effectiveThreadCode);
      if (matchKeys.contains(key) ||
          (item.threadBrand == ThreadBrand.brother &&
              brotherFallbackKeys.contains(
                (item.brotherIndex, item.colorR, item.colorG, item.colorB),
              ))) {
        matched.add(item.id);
      }
    }
    if (matched.isEmpty) return 0;
    _selectedObjectIds = matched;
    _selectedNodeHandle = null;
    _safeNotify();
    return matched.length;
  }

  /// Selects all active objects sharing the same [StitchType] as any currently
  /// selected object.
  int selectSameStitchType() {
    final sel = selectedItems;
    if (sel.isEmpty) return 0;
    final types = sel.map((i) => i.stitchType).toSet();
    final matched = activeItems
        .where((i) => types.contains(i.stitchType))
        .map((i) => i.id)
        .toSet();
    if (matched.isEmpty) return 0;
    _selectedObjectIds = matched;
    _selectedNodeHandle = null;
    _safeNotify();
    return matched.length;
  }

  StudioItem _itemToDesignSpace(StudioItem item) {
    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    final xformedObj = transformStudioObject(
      item.baseObject,
      centerX: _baseCenterX,
      centerY: _baseCenterY,
      scaleX: sx,
      scaleY: sy,
      rotationDeg: _rotationDeg,
    );
    final xformedBezier = item.bezierPath == null
        ? null
        : transformBezierPath(
            item.bezierPath!,
            centerX: _baseCenterX,
            centerY: _baseCenterY,
            scaleX: sx,
            scaleY: sy,
            rotationDeg: _rotationDeg,
          );
    StudioTextMeta? xformedText = item.textMeta;
    if (xformedText != null &&
        ((sx - 1.0).abs() > 1e-6 ||
            (sy - 1.0).abs() > 1e-6 ||
            _rotationDeg.abs() > 1e-6)) {
      final rad = _rotationDeg * math.pi / 180.0;
      final cosA = math.cos(rad);
      final sinA = math.sin(rad);
      final px = (xformedText.originX - _baseCenterX) * sx;
      final py = (xformedText.originY - _baseCenterY) * sy;
      xformedText = xformedText.copyWith(
        originX: _baseCenterX + px * cosA - py * sinA,
        originY: _baseCenterY + px * sinA + py * cosA,
      );
    }
    return item.copyWith(
      baseObject: xformedObj,
      bezierPath: xformedBezier,
      textMeta: xformedText,
      locked: false,
      excluded: false,
    );
  }

  /// Copies selected active objects into the cross-tab internal clipboard in
  /// design-mm space.
  int copySelectedObjects() {
    final targets = selectedItems;
    if (targets.isEmpty) return 0;
    final copied = targets.map(_itemToDesignSpace).toList(growable: false);
    StudioClipboard.instance.setItems(copied);
    return copied.length;
  }

  /// Copies unlocked selected objects into the internal clipboard and removes
  /// them from the active document (Undo-able).
  int cutSelectedObjects() {
    final unlocked = selectedItems.where((i) => !i.locked).toList(growable: false);
    if (unlocked.isEmpty) return 0;
    final copied = unlocked.map(_itemToDesignSpace).toList(growable: false);
    StudioClipboard.instance.setItems(copied);
    excludeObjects(unlocked.map((i) => i.id).toSet());
    return copied.length;
  }

  /// Pastes objects from the cross-tab internal clipboard. When [inPlace] is
  /// `false`, shifts by a cumulative `+offsetMm` diagonal offset clamped inside
  /// the active hoop.
  int pasteFromClipboard({bool inPlace = false, double offsetMm = 3.0}) {
    final clipItems = StudioClipboard.instance.items;
    if (clipItems.isEmpty) return 0;

    final hasExisting = _items.isNotEmpty;
    final rawOffset = inPlace
        ? 0.0
        : offsetMm * (StudioClipboard.instance.pasteCount + 1);

    final clipBounds = computeObjectsBounds(
      clipItems.map((i) => i.baseObject).toList(growable: false),
    );
    final oldCx = hasExisting
        ? (_activeBounds.minX + _activeBounds.maxX) * 0.5
        : (clipBounds.minX + clipBounds.maxX) * 0.5;
    final oldCy = hasExisting
        ? (_activeBounds.minY + _activeBounds.maxY) * 0.5
        : (clipBounds.minY + clipBounds.maxY) * 0.5;

    double clampShift(double minV, double maxV, double halfHoop, double shift) {
      if (shift.abs() < 1e-6) return 0.0;
      if (maxV + shift <= halfHoop && minV + shift >= -halfHoop) return shift;
      if (halfHoop - maxV >= 0.5) return math.min(shift, halfHoop - maxV);
      if (minV - shift.abs() >= -halfHoop) return -shift.abs();
      return (halfHoop - maxV).clamp(-shift.abs(), shift.abs());
    }

    final minXHoop = clipBounds.minX - oldCx + (hasExisting ? _offsetXMm : 0.0);
    final maxXHoop = clipBounds.maxX - oldCx + (hasExisting ? _offsetXMm : 0.0);
    final minYHoop = clipBounds.minY - oldCy + (hasExisting ? _offsetYMm : 0.0);
    final maxYHoop = clipBounds.maxY - oldCy + (hasExisting ? _offsetYMm : 0.0);

    final dxDesignMm = inPlace
        ? 0.0
        : clampShift(minXHoop, maxXHoop, _machinePreset.hoopWidthMm * 0.5, rawOffset);
    final dyDesignMm = inPlace
        ? 0.0
        : clampShift(minYHoop, maxYHoop, _machinePreset.hoopHeightMm * 0.5, rawOffset);

    final sx = hasExisting && _baseWidthMm > 1e-4
        ? _targetWidthMm / _baseWidthMm
        : 1.0;
    final sy = hasExisting && _baseHeightMm > 1e-4
        ? _targetHeightMm / _baseHeightMm
        : 1.0;

    Point2D toBase(Point2D p) {
      final shifted = Point2D(x: p.x + dxDesignMm, y: p.y + dyDesignMm);
      return hasExisting
          ? inverseTransformPoint(
              shifted,
              centerX: _baseCenterX,
              centerY: _baseCenterY,
              scaleX: sx,
              scaleY: sy,
              rotationDeg: _rotationDeg,
            )
          : shifted;
    }

    Polygon2D mapPoly(Polygon2D poly) {
      final nextOuter = poly.outer.map(toBase).toList(growable: false);
      final nextHoles = poly.holes
          .map((h) => Ring2D(points: h.points.map(toBase).toList(growable: false)))
          .toList(growable: false);
      double area = poly.areaMm2;
      if (area >= 0) {
        final holeA = nextHoles.fold<double>(
          0.0,
          (sum, h) => sum + computeRingAreaMm2(h.points),
        );
        area = math.max(0.0, computeRingAreaMm2(nextOuter) - holeA);
      }
      return Polygon2D(outer: nextOuter, holes: nextHoles, areaMm2: area);
    }

    _pushUndo();
    final groupMap = <String, String>{};
    final created = <StudioItem>[];
    final createdIds = <String>{};

    for (final item in clipItems) {
      final newId = 'manual_${++_manualIdCounter}';
      String? newGroupId;
      if (item.groupId != null) {
        newGroupId = groupMap.putIfAbsent(
          item.groupId!,
          () => 'G${++_groupCounter}',
        );
      }
      final base = item.baseObject;
      final sr = base.satinRails;
      final nextRails = sr == null
          ? null
          : SatinRails(
              railA: sr.railA.map(toBase).toList(growable: false),
              railB: sr.railB.map(toBase).toList(growable: false),
              rungs: sr.rungs
                  .map((r) => Ring2D(points: r.points.map(toBase).toList(growable: false)))
                  .toList(growable: false),
              reverseMode: sr.reverseMode,
            );
      final nextObj = copyStudioObject(
        base,
        id: newId,
        polygons: base.polygons.map(mapPoly).toList(growable: false),
        satinRails: nextRails,
      );
      final nextBezier = item.bezierPath?.copyWith(
              anchors: item.bezierPath!.anchors
                  .map(
                    (a) => BezierAnchor(
                      position: toBase(a.position),
                      inHandle: a.inHandle == null ? null : toBase(a.inHandle!),
                      outHandle: a.outHandle == null ? null : toBase(a.outHandle!),
                      mode: a.mode,
                    ),
                  )
                  .toList(growable: false),
            );
      final nextText = item.textMeta == null
          ? null
          : () {
              final p = toBase(
                Point2D(x: item.textMeta!.originX, y: item.textMeta!.originY),
              );
              return item.textMeta!.copyWith(originX: p.x, originY: p.y);
            }();
      created.add(item.copyWith(
        baseObject: nextObj,
        locked: false,
        excluded: false,
        groupId: newGroupId,
        bezierPath: nextBezier,
        textMeta: nextText,
      ));
      createdIds.add(newId);
    }

    if (!hasExisting) {
      final b = computeObjectsBounds(
        created.map((i) => i.baseObject).toList(growable: false),
      );
      _baseWidthMm = math.max(1.0, b.maxX - b.minX);
      _baseHeightMm = math.max(1.0, b.maxY - b.minY);
      _baseCenterX = (b.minX + b.maxX) * 0.5;
      _baseCenterY = (b.minY + b.maxY) * 0.5;
      _targetWidthMm = _baseWidthMm;
      _targetHeightMm = _baseHeightMm;
      _rotationDeg = 0.0;
      _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
      _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
      _items = created;
    } else {
      _items = [...activeItems, ...created, ...excludedItems];
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    }

    _selectedObjectIds = createdIds;
    _selectedNodeHandle = null;
    if (!inPlace) {
      StudioClipboard.instance.incrementPasteCount();
    }
    _scheduleRegenerate(immediate: true);
    return created.length;
  }

  /// Duplicates every unlocked selected object offset by `(+offsetMm, +offsetMm)`
  /// (default `(+3.0, +3.0) mm`), clamped inside the active machine hoop bounds
  /// when near an edge, assigns fresh unique IDs (and fresh group IDs for
  /// grouped selections), selects the duplicates, supports Undo/Redo, and
  /// regenerates stitches.
  void duplicateSelectedObjects({double offsetMm = 3.0}) {
    final targets = selectedItems.where((i) => !i.locked).toList();
    if (targets.isEmpty) return;

    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;

    // Compute current hoop-mm bounds of the selected targets to clamp offset
    // cleanly inside the active machine hoop when near an edge.
    final selTransformed = <StudioObject>[];
    for (final item in targets) {
      final tIdx = _transformedActiveObjects.indexWhere((o) => o.id == item.id);
      selTransformed.add(
        tIdx >= 0 ? _transformedActiveObjects[tIdx] : item.baseObject,
      );
    }
    final selBoundsDesign = computeObjectsBounds(selTransformed);
    final designCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final designCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    final selMinXHoop = selBoundsDesign.minX - designCx + _offsetXMm;
    final selMaxXHoop = selBoundsDesign.maxX - designCx + _offsetXMm;
    final selMinYHoop = selBoundsDesign.minY - designCy + _offsetYMm;
    final selMaxYHoop = selBoundsDesign.maxY - designCy + _offsetYMm;

    double clampAxisOffset(double minH, double maxH, double halfHoop) {
      if (maxH + offsetMm <= halfHoop && minH + offsetMm >= -halfHoop) {
        return offsetMm;
      }
      if (halfHoop - maxH >= 0.5) {
        return math.min(offsetMm, halfHoop - maxH);
      }
      if (minH - offsetMm >= -halfHoop) {
        return -offsetMm;
      }
      return (halfHoop - maxH).clamp(-offsetMm, offsetMm);
    }

    final dxDesignMm = clampAxisOffset(
      selMinXHoop,
      selMaxXHoop,
      _machinePreset.hoopWidthMm * 0.5,
    );
    final dyDesignMm = clampAxisOffset(
      selMinYHoop,
      selMaxYHoop,
      _machinePreset.hoopHeightMm * 0.5,
    );

    final rad = -_rotationDeg * math.pi / 180.0;
    final cosA = math.cos(rad);
    final sinA = math.sin(rad);
    final safeSx = sx.abs() < 1e-6 ? 1.0 : sx;
    final safeSy = sy.abs() < 1e-6 ? 1.0 : sy;
    final baseDx = (dxDesignMm * cosA - dyDesignMm * sinA) / safeSx;
    final baseDy = (dxDesignMm * sinA + dyDesignMm * cosA) / safeSy;

    final oldCx = designCx;
    final oldCy = designCy;

    _pushUndo();
    final groupMap = <String, String>{};
    final created = <StudioItem>[];
    final createdIds = <String>{};

    for (final item in targets) {
      final newId = 'manual_${++_manualIdCounter}';
      String? newGroupId;
      if (item.groupId != null) {
        newGroupId = groupMap.putIfAbsent(
          item.groupId!,
          () => 'G${++_groupCounter}',
        );
      }
      final movedObj = copyStudioObject(
        translateStudioObject(item.baseObject, baseDx, baseDy),
        id: newId,
      );
      created.add(item.copyWith(
        baseObject: movedObj,
        locked: false,
        excluded: false,
        groupId: newGroupId,
        bezierPath: item.bezierPath == null
            ? null
            : translateBezierPath(item.bezierPath!, baseDx, baseDy),
        textMeta: item.textMeta?.translate(baseDx, baseDy),
      ));
      createdIds.add(newId);
    }

    _items = [...activeItems, ...created, ...excludedItems];
    _selectedObjectIds = createdIds;
    _selectedNodeHandle = null;
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _lastTransform = LastTransformRecord(
      kind: LastTransformKind.duplicate,
      duplicateOffsetMm: offsetMm,
    );
    _scheduleRegenerate(immediate: true);
  }

  // ---------------------------------------------------------------------------
  // Arrange (Z-Order), Distribute, Per-Object Scale/Rotate/Shear & Repeat
  // ---------------------------------------------------------------------------

  /// Reorders selected active objects along the Z-stack (`activeItems` index;
  /// higher index renders on top / sews later).
  bool arrangeSelectedObjects(ZOrderAction action) {
    final selIds = _selectedObjectIds;
    if (selIds.isEmpty) return false;
    final active = activeItems;
    if (active.length <= 1) return false;
    final next = List<StudioItem>.from(active);
    var changed = false;

    switch (action) {
      case ZOrderAction.bringToFront:
        final stay = next.where((i) => !selIds.contains(i.id)).toList();
        final moving = next.where((i) => selIds.contains(i.id)).toList();
        final combined = [...stay, ...moving];
        for (var i = 0; i < next.length; i++) {
          if (combined[i].id != next[i].id) {
            changed = true;
            break;
          }
        }
        if (changed) {
          next
            ..clear()
            ..addAll(combined);
        }
      case ZOrderAction.sendToBack:
        final moving = next.where((i) => selIds.contains(i.id)).toList();
        final stay = next.where((i) => !selIds.contains(i.id)).toList();
        final combined = [...moving, ...stay];
        for (var i = 0; i < next.length; i++) {
          if (combined[i].id != next[i].id) {
            changed = true;
            break;
          }
        }
        if (changed) {
          next
            ..clear()
            ..addAll(combined);
        }
      case ZOrderAction.bringForward:
        for (var i = next.length - 2; i >= 0; i--) {
          if (selIds.contains(next[i].id) && !selIds.contains(next[i + 1].id)) {
            final tmp = next[i];
            next[i] = next[i + 1];
            next[i + 1] = tmp;
            changed = true;
          }
        }
      case ZOrderAction.sendBackward:
        for (var i = 1; i < next.length; i++) {
          if (selIds.contains(next[i].id) && !selIds.contains(next[i - 1].id)) {
            final tmp = next[i];
            next[i] = next[i - 1];
            next[i - 1] = tmp;
            changed = true;
          }
        }
    }

    if (!changed) return false;
    _pushUndo();
    _items = [...next, ...excludedItems];
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Distributes 3+ unlocked selected objects evenly along X or Y while
  /// keeping the two outer anchor objects fixed.
  bool distributeSelectedObjects(VectorDistribution distribution) {
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.length < 3) return false;

    final entries = unlocked.map((item) {
      final b = objectBounds(item.baseObject);
      return (
        item: item,
        bounds: b,
        cx: (b.minX + b.maxX) * 0.5,
        cy: (b.minY + b.maxY) * 0.5,
        w: b.maxX - b.minX,
        h: b.maxY - b.minY,
      );
    }).toList();

    final deltas = <String, ({double dx, double dy})>{};
    var anyMoved = false;

    switch (distribution) {
      case VectorDistribution.horizontalCenters:
        entries.sort((a, b) => a.cx.compareTo(b.cx));
        final firstCx = entries.first.cx;
        final step = (entries.last.cx - firstCx) / (entries.length - 1);
        for (var i = 1; i < entries.length - 1; i++) {
          final dx = (firstCx + step * i) - entries[i].cx;
          if (dx.abs() > 1e-4) anyMoved = true;
          deltas[entries[i].item.id] = (dx: dx, dy: 0.0);
        }
      case VectorDistribution.verticalCenters:
        entries.sort((a, b) => a.cy.compareTo(b.cy));
        final firstCy = entries.first.cy;
        final step = (entries.last.cy - firstCy) / (entries.length - 1);
        for (var i = 1; i < entries.length - 1; i++) {
          final dy = (firstCy + step * i) - entries[i].cy;
          if (dy.abs() > 1e-4) anyMoved = true;
          deltas[entries[i].item.id] = (dx: 0.0, dy: dy);
        }
      case VectorDistribution.horizontalSpacing:
        entries.sort((a, b) => a.bounds.minX.compareTo(b.bounds.minX));
        final totalSpan = entries.last.bounds.maxX - entries.first.bounds.minX;
        final sumWidths = entries.fold<double>(0.0, (s, e) => s + e.w);
        final gap = (totalSpan - sumWidths) / (entries.length - 1);
        var cursor = entries.first.bounds.maxX + gap;
        for (var i = 1; i < entries.length - 1; i++) {
          final dx = cursor - entries[i].bounds.minX;
          if (dx.abs() > 1e-4) anyMoved = true;
          deltas[entries[i].item.id] = (dx: dx, dy: 0.0);
          cursor += entries[i].w + gap;
        }
      case VectorDistribution.verticalSpacing:
        entries.sort((a, b) => a.bounds.minY.compareTo(b.bounds.minY));
        final totalSpan = entries.last.bounds.maxY - entries.first.bounds.minY;
        final sumHeights = entries.fold<double>(0.0, (s, e) => s + e.h);
        final gap = (totalSpan - sumHeights) / (entries.length - 1);
        var cursor = entries.first.bounds.maxY + gap;
        for (var i = 1; i < entries.length - 1; i++) {
          final dy = cursor - entries[i].bounds.minY;
          if (dy.abs() > 1e-4) anyMoved = true;
          deltas[entries[i].item.id] = (dx: 0.0, dy: dy);
          cursor += entries[i].h + gap;
        }
    }

    if (!anyMoved) return false;
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _pushUndo();
    _items = _items.map((item) {
      final d = deltas[item.id];
      if (d == null) return item;
      return item.copyWith(
        baseObject: translateStudioObject(item.baseObject, d.dx, d.dy),
        bezierPath: item.bezierPath == null
            ? null
            : translateBezierPath(item.bezierPath!, d.dx, d.dy),
        textMeta: item.textMeta?.translate(d.dx, d.dy),
        rectMeta: item.rectMeta?.translate(d.dx, d.dy),
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Returns the axis-aligned bounding box of unlocked selected objects in
  /// design-mm space, or `null` if no unlocked objects are selected.
  Bounds2D? unlockedSelectionBoundsDesignMm() {
    final unlockedIds = selectedItems
        .where((i) => !i.locked)
        .map((i) => i.id)
        .toSet();
    if (unlockedIds.isEmpty) return null;
    final objs = visibleTransformedObjects
        .where((o) => unlockedIds.contains(o.id))
        .toList(growable: false);
    if (objs.isEmpty) return null;
    return computeObjectsBounds(objs);
  }

  Point2D _designToBasePoint(Point2D designPt) {
    final sx = _baseWidthMm > 1e-4 ? _targetWidthMm / _baseWidthMm : 1.0;
    final sy = _baseHeightMm > 1e-4 ? _targetHeightMm / _baseHeightMm : 1.0;
    return inverseTransformPoint(
      designPt,
      centerX: _baseCenterX,
      centerY: _baseCenterY,
      scaleX: sx,
      scaleY: sy,
      rotationDeg: _rotationDeg,
    );
  }

  void beginSelectionTransform({required Point2D pivotDesignMm}) {
    if (_isTransformingSelection) return;
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.isEmpty) return;
    _debounceTimer?.cancel();
    _genNonce++;
    _isBusy = false;
    _isTransformingSelection = true;
    _transformDragStartItems = List<StudioItem>.from(_items);
    _transformDragPivotBase = _designToBasePoint(pivotDesignMm);
    _pushUndo();
  }

  void previewSelectionScale({
    required double scaleX,
    required double scaleY,
  }) {
    final startItems = _transformDragStartItems;
    final pivot = _transformDragPivotBase;
    if (!_isTransformingSelection || startItems == null || pivot == null) {
      return;
    }
    final safeSx = scaleX.clamp(0.05, 20.0);
    final safeSy = scaleY.clamp(0.05, 20.0);
    final unlockedIds = startItems
        .where((i) => !i.excluded && !i.locked && _selectedObjectIds.contains(i.id))
        .map((i) => i.id)
        .toSet();
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _items = startItems.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: scaleStudioObject(
          item.baseObject,
          pivotX: pivot.x,
          pivotY: pivot.y,
          scaleX: safeSx,
          scaleY: safeSy,
        ),
        bezierPath: item.bezierPath == null
            ? null
            : scaleBezierPath(
                item.bezierPath!,
                pivotX: pivot.x,
                pivotY: pivot.y,
                scaleX: safeSx,
                scaleY: safeSy,
              ),
        textMeta: null,
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _safeNotify();
  }

  void previewSelectionRotate({required double angleDeg}) {
    final startItems = _transformDragStartItems;
    final pivot = _transformDragPivotBase;
    if (!_isTransformingSelection || startItems == null || pivot == null) {
      return;
    }
    final unlockedIds = startItems
        .where((i) => !i.excluded && !i.locked && _selectedObjectIds.contains(i.id))
        .map((i) => i.id)
        .toSet();
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _items = startItems.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: rotateStudioObject(
          item.baseObject,
          pivotX: pivot.x,
          pivotY: pivot.y,
          angleDeg: angleDeg,
        ),
        bezierPath: item.bezierPath == null
            ? null
            : rotateBezierPath(
                item.bezierPath!,
                pivotX: pivot.x,
                pivotY: pivot.y,
                angleDeg: angleDeg,
              ),
        textMeta: null,
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _safeNotify();
  }

  void endSelectionTransform({LastTransformRecord? record}) {
    if (!_isTransformingSelection) return;
    _isTransformingSelection = false;
    _transformDragStartItems = null;
    _transformDragPivotBase = null;
    if (record != null) {
      _lastTransform = record;
    }
    _scheduleRegenerate(immediate: true);
  }

  void scaleSelectedObjects({
    required double scaleX,
    required double scaleY,
    bool recordLastTransform = true,
  }) {
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.isEmpty) return;
    final safeSx = scaleX.clamp(0.05, 20.0);
    final safeSy = scaleY.clamp(0.05, 20.0);
    if ((safeSx - 1.0).abs() < 1e-4 && (safeSy - 1.0).abs() < 1e-4) return;
    final b = computeObjectsBounds(
      unlocked.map((i) => i.baseObject).toList(growable: false),
    );
    final pivotX = (b.minX + b.maxX) * 0.5;
    final pivotY = (b.minY + b.maxY) * 0.5;
    final unlockedIds = unlocked.map((i) => i.id).toSet();
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _pushUndo();
    _items = _items.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: scaleStudioObject(
          item.baseObject,
          pivotX: pivotX,
          pivotY: pivotY,
          scaleX: safeSx,
          scaleY: safeSy,
        ),
        bezierPath: item.bezierPath == null
            ? null
            : scaleBezierPath(
                item.bezierPath!,
                pivotX: pivotX,
                pivotY: pivotY,
                scaleX: safeSx,
                scaleY: safeSy,
              ),
        textMeta: null,
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    if (recordLastTransform) {
      _lastTransform = LastTransformRecord(
        kind: LastTransformKind.scale,
        scaleX: safeSx,
        scaleY: safeSy,
      );
    }
    _scheduleRegenerate(immediate: true);
  }

  void rotateSelectedObjects(
    double angleDeg, {
    bool recordLastTransform = true,
  }) {
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.isEmpty || angleDeg.abs() < 1e-4) return;
    final b = computeObjectsBounds(
      unlocked.map((i) => i.baseObject).toList(growable: false),
    );
    final pivotX = (b.minX + b.maxX) * 0.5;
    final pivotY = (b.minY + b.maxY) * 0.5;
    final unlockedIds = unlocked.map((i) => i.id).toSet();
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _pushUndo();
    _items = _items.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: rotateStudioObject(
          item.baseObject,
          pivotX: pivotX,
          pivotY: pivotY,
          angleDeg: angleDeg,
        ),
        bezierPath: item.bezierPath == null
            ? null
            : rotateBezierPath(
                item.bezierPath!,
                pivotX: pivotX,
                pivotY: pivotY,
                angleDeg: angleDeg,
              ),
        textMeta: null,
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    if (recordLastTransform) {
      _lastTransform = LastTransformRecord(
        kind: LastTransformKind.rotate,
        angleDeg: angleDeg,
      );
    }
    _scheduleRegenerate(immediate: true);
  }

  void shearSelectedObjects({
    double shearXDeg = 0.0,
    double shearYDeg = 0.0,
    bool recordLastTransform = true,
  }) {
    final sxDeg = shearXDeg.clamp(-60.0, 60.0);
    final syDeg = shearYDeg.clamp(-60.0, 60.0);
    if (sxDeg.abs() < 1e-4 && syDeg.abs() < 1e-4) return;
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.isEmpty) return;
    final b = computeObjectsBounds(
      unlocked.map((i) => i.baseObject).toList(growable: false),
    );
    final pivotX = (b.minX + b.maxX) * 0.5;
    final pivotY = (b.minY + b.maxY) * 0.5;
    final unlockedIds = unlocked.map((i) => i.id).toSet();
    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

    _pushUndo();
    _items = _items.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: shearStudioObject(
          item.baseObject,
          pivotX: pivotX,
          pivotY: pivotY,
          shearXDeg: sxDeg,
          shearYDeg: syDeg,
        ),
        bezierPath: item.bezierPath == null
            ? null
            : shearBezierPath(
                item.bezierPath!,
                pivotX: pivotX,
                pivotY: pivotY,
                shearXDeg: sxDeg,
                shearYDeg: syDeg,
              ),
        textMeta: null,
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    if (recordLastTransform) {
      _lastTransform = LastTransformRecord(
        kind: LastTransformKind.shear,
        shearXDeg: sxDeg,
        shearYDeg: syDeg,
      );
    }
    _scheduleRegenerate(immediate: true);
  }

  /// Repeats the last recorded translate, scale, rotate, shear, or duplicate
  /// transform on the current unlocked selection (`Ctrl+Alt+D`).
  bool transformAgain() {
    final rec = _lastTransform;
    if (rec == null || !hasUnlockedSelection) return false;
    switch (rec.kind) {
      case LastTransformKind.translate:
        final unlocked = selectedItems.where((i) => !i.locked).toList();
        if (unlocked.isEmpty) return false;
        final unlockedIds = unlocked.map((i) => i.id).toSet();
        final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
        final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
        _pushUndo();
        _items = _items.map((item) {
          if (!unlockedIds.contains(item.id)) return item;
          return item.copyWith(
            baseObject: translateStudioObject(item.baseObject, rec.dx, rec.dy),
            bezierPath: item.bezierPath == null
                ? null
                : translateBezierPath(item.bezierPath!, rec.dx, rec.dy),
            textMeta: item.textMeta?.translate(rec.dx, rec.dy),
          );
        }).toList();
        _rebuildTransformedObjects();
        final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
        final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
        _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
        _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
        _scheduleRegenerate(immediate: true);
        return true;
      case LastTransformKind.scale:
        scaleSelectedObjects(scaleX: rec.scaleX, scaleY: rec.scaleY);
        return true;
      case LastTransformKind.rotate:
        rotateSelectedObjects(rec.angleDeg);
        return true;
      case LastTransformKind.shear:
        shearSelectedObjects(
          shearXDeg: rec.shearXDeg,
          shearYDeg: rec.shearYDeg,
        );
        return true;
      case LastTransformKind.duplicate:
        duplicateSelectedObjects(offsetMm: rec.duplicateOffsetMm);
        return true;
    }
  }

  // ---------------------------------------------------------------------------
  // Object Operations (Sequence Panel & Inspector)
  // ---------------------------------------------------------------------------

  void toggleObjectVisibility(String id) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    _pushUndo();
    final item = _items[idx];
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(
      baseObject: copyStudioObject(item.baseObject, visible: !item.visible),
    );
    _items = nextItems;
    _scheduleRegenerate(immediate: true);
  }

  void toggleObjectLock(String id) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0) return;
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = nextItems[idx].copyWith(locked: !nextItems[idx].locked);
    _items = nextItems;
    _currentRevision = ++_revisionSeq;
    _safeNotify();
  }

  void excludeObjects(Set<String> ids) {
    if (ids.isEmpty) return;
    var changed = false;
    final nextItems = List<StudioItem>.from(_items);
    for (var i = 0; i < nextItems.length; i++) {
      final item = nextItems[i];
      if (!item.excluded && !item.locked && ids.contains(item.id)) {
        if (!changed) {
          _pushUndo();
          changed = true;
        }
        nextItems[i] = item.copyWith(excluded: true);
      }
    }
    if (!changed) return;
    _items = nextItems;
    _selectedObjectIds =
        _selectedObjectIds.where((id) => !ids.contains(id)).toSet();
    if (_selectedNodeHandle != null &&
        ids.contains(_selectedNodeHandle!.objectId)) {
      _selectedNodeHandle = null;
    }
    _scheduleRegenerate(immediate: true);
  }

  void excludeSelectedObjects() => excludeObjects(_selectedObjectIds);

  void restoreAllExcluded() {
    if (excludedCount == 0) return;
    _pushUndo();
    _items = _items.map((i) => i.copyWith(excluded: false)).toList();
    _scheduleRegenerate(immediate: true);
  }

  void reorderActiveObject(
    int oldIndex,
    int newIndex, {
    bool indexAdjusted = false,
  }) {
    final active = activeItems;
    if (oldIndex < 0 || oldIndex >= active.length) return;
    var target = newIndex;
    if (!indexAdjusted && oldIndex < target) target -= 1;
    target = target.clamp(0, active.length - 1);
    if (oldIndex == target) return;

    _pushUndo();
    final reordered = List<StudioItem>.from(active);
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(target, moved);
    final excluded = excludedItems;
    _items = [...reordered, ...excluded];
    _scheduleRegenerate(immediate: true);
  }

  void moveObjectByDelta(String id, int delta) {
    final active = activeItems;
    final idx = active.indexWhere((i) => i.id == id);
    if (idx < 0) return;
    final target = (idx + delta).clamp(0, active.length - 1);
    if (idx == target) return;

    _pushUndo();
    final reordered = List<StudioItem>.from(active);
    final moved = reordered.removeAt(idx);
    reordered.insert(target, moved);
    _items = [...reordered, ...excludedItems];
    _scheduleRegenerate(immediate: true);
  }

  Future<void> autorouteSequence() async {
    final active = activeItems;
    if (active.length <= 1) return;

    try {
      final orderIds = await engine.autorouteObjectOrder(
        objects: active.map((i) => i.baseObject).toList(growable: false),
      );
      if (_disposed || orderIds.isEmpty) return;

      final byId = {for (final i in active) i.id: i};
      final reordered = <StudioItem>[];
      for (final id in orderIds) {
        final item = byId.remove(id);
        if (item != null) reordered.add(item);
      }
      reordered.addAll(byId.values);

      _pushUndo();
      _items = [...reordered, ...excludedItems];
      await regenerateStitches(immediate: true);
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
    }
  }

  void updateObjectParams(
    String id,
    StitchParams params, {
    bool immediate = false,
  }) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    if (immediate) {
      _pushUndo();
    } else {
      _currentRevision = ++_revisionSeq;
    }
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = nextItems[idx].copyWith(
      baseObject: copyStudioObject(nextItems[idx].baseObject, params: params),
    );
    _items = nextItems;
    _scheduleRegenerate(immediate: immediate);
  }

  void updateObjectStitchType(String id, StitchType type) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    if (_items[idx].stitchType == type) return;
    _pushUndo();
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = nextItems[idx].copyWith(
      baseObject: copyStudioObject(nextItems[idx].baseObject, stitchType: type),
    );
    _items = nextItems;
    _scheduleRegenerate(immediate: true);
  }

  void updateObjectColor(String id, BrotherThreadColor color) {
    updateObjectThreadSwatch(id, ThreadSwatch.fromBrother(color));
  }

  void batchUpdateSelectedStitchType(StitchType type) {
    if (_selectedObjectIds.isEmpty) return;
    _pushUndo();
    _items = _items.map((item) {
      if (!item.excluded && !item.locked && _selectedObjectIds.contains(item.id)) {
        return item.copyWith(
          baseObject: copyStudioObject(item.baseObject, stitchType: type),
        );
      }
      return item;
    }).toList();
    _scheduleRegenerate(immediate: true);
  }

  void batchUpdateSelectedColor(BrotherThreadColor color) {
    batchUpdateSelectedThreadSwatch(ThreadSwatch.fromBrother(color));
  }

  // ---------------------------------------------------------------------------
  // Phase 9 (v0.9.0): Text / Lettering, Auto-Satin, Variable Angles,
  // Fabric Presets, Multi-Brand Thread Charts & Colorways
  // ---------------------------------------------------------------------------

  /// Creates an editable Text / Lettering object using the Rust glyph engine.
  Future<bool> createTextObject(StudioTextMeta meta) async {
    if (meta.text.trim().isEmpty) return false;
    try {
      final hasExisting = _items.isNotEmpty;
      final sx = hasExisting && _baseWidthMm > 1e-4
          ? _targetWidthMm / _baseWidthMm
          : 1.0;
      final sy = hasExisting && _baseHeightMm > 1e-4
          ? _targetHeightMm / _baseHeightMm
          : 1.0;
      final baseOrigin = hasExisting
          ? inverseTransformPoint(
              Point2D(x: meta.originX, y: meta.originY),
              centerX: _baseCenterX,
              centerY: _baseCenterY,
              scaleX: sx,
              scaleY: sy,
              rotationDeg: _rotationDeg,
            )
          : Point2D(x: meta.originX, y: meta.originY);
      final baseMeta = meta.copyWith(
        originX: baseOrigin.x,
        originY: baseOrigin.y,
      );

      final polys = await engine.generateTextPolygons(
        text: baseMeta.text,
        fontStyle: baseMeta.fontStyle,
        fontSizeMm: baseMeta.fontSizeMm,
        letterSpacingMm: baseMeta.letterSpacingMm,
        alignment: baseMeta.alignment,
        arcAngleDeg: baseMeta.arcAngleDeg,
        arcRadiusMm: baseMeta.arcRadiusMm,
        originX: baseMeta.originX,
        originY: baseMeta.originY,
      );
      if (_disposed || polys.isEmpty) return false;

      final color = activeDrawColor;
      final sampled = _sampledStyle;
      final swatch = sampled?.swatch ??
          (_activeThreadBrand == ThreadBrand.brother
              ? ThreadSwatch.fromBrother(color)
              : ThreadCharts.findNearest(
                  _activeThreadBrand,
                  color.r,
                  color.g,
                  color.b,
                ));
      var params = copyStitchParams(
        sampled?.stitchParams ?? defaultStitchParams(),
        maxStitchLengthMm: math.min(
          sampled?.stitchParams.maxStitchLengthMm ?? 3.0,
          _machinePreset.maxStitchLengthMm,
        ),
      );
      if (sampled == null && _activeFabricPresetId != null) {
        params = FabricPresets.byId(_activeFabricPresetId!).applyToParams(params);
      }

      final newObj = StudioObject(
        id: 'manual_${++_manualIdCounter}',
        brotherIndex: swatch.brotherFallbackIndex,
        brotherName: swatch.name,
        colorR: swatch.r,
        colorG: swatch.g,
        colorB: swatch.b,
        visible: true,
        isDarkOutline: false,
        stitchType: StitchType.tatamiFill,
        polygons: polys,
        params: params,
        hasFill: sampled?.hasFill ?? true,
        strokeColorIndex: sampled?.strokeColorIndex,
        strokeWidthMm: sampled?.strokeWidthMm ?? 0.0,
      );
      final newItem = StudioItem(
        baseObject: newObj,
        textMeta: baseMeta,
        threadBrand: swatch.brand,
        threadCode: swatch.code,
        threadName: swatch.name,
        fabricPresetId: sampled?.fabricPresetId ?? _activeFabricPresetId,
        hasFill: sampled?.hasFill ?? true,
        strokeColorIndex: sampled?.strokeColorIndex,
        strokeWidthMm: sampled?.strokeWidthMm ?? 0.0,
      );

      _pushUndo();
      if (!hasExisting) {
        final b = objectBounds(newObj);
        _baseWidthMm = math.max(1.0, b.maxX - b.minX);
        _baseHeightMm = math.max(1.0, b.maxY - b.minY);
        _baseCenterX = (b.minX + b.maxX) * 0.5;
        _baseCenterY = (b.minY + b.maxY) * 0.5;
        _targetWidthMm = _baseWidthMm;
        _targetHeightMm = _baseHeightMm;
        _rotationDeg = 0.0;
        _offsetXMm = _baseCenterX.clamp(-200.0, 200.0);
        _offsetYMm = _baseCenterY.clamp(-200.0, 200.0);
        _items = [newItem];
      } else {
        final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
        final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
        _items = [..._items, newItem];
        _rebuildTransformedObjects();
        final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
        final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
        _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
        _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      }

      _selectedObjectIds = {newObj.id};
      _selectedNodeHandle = null;
      _activeTool = StudioTool.select;
      _scheduleRegenerate(immediate: true);
      return true;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return false;
    }
  }

  /// Regenerates glyph polygons for an existing editable Text object.
  Future<bool> updateObjectTextMeta(
    String id,
    StudioTextMeta nextMeta, {
    bool immediate = true,
  }) async {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return false;
    if (nextMeta.text.trim().isEmpty) return false;

    try {
      List<Polygon2D> polys;
      final customParser = nextMeta.customFontName != null
          ? _customFonts[nextMeta.customFontName!]
          : null;
      if (customParser != null) {
        polys = customParser.layoutTextPolygons(
          text: nextMeta.text,
          fontSizeMm: nextMeta.fontSizeMm,
          letterSpacingMm: nextMeta.letterSpacingMm,
          alignment: nextMeta.alignment,
          originX: nextMeta.originX,
          originY: nextMeta.originY,
        );
      } else {
        polys = await engine.generateTextPolygons(
          text: nextMeta.text,
          fontStyle: nextMeta.fontStyle,
          fontSizeMm: nextMeta.fontSizeMm,
          letterSpacingMm: nextMeta.letterSpacingMm,
          alignment: nextMeta.alignment,
          arcAngleDeg: nextMeta.pathObjectId == null ? nextMeta.arcAngleDeg : 0.0,
          arcRadiusMm: nextMeta.arcRadiusMm,
          originX: nextMeta.originX,
          originY: nextMeta.originY,
        );
      }

      if (nextMeta.pathObjectId != null && polys.isNotEmpty) {
        StudioItem? pathItem;
        for (final it in _items) {
          if (it.id == nextMeta.pathObjectId && !it.excluded) {
            pathItem = it;
            break;
          }
        }
        if (pathItem != null) {
          final pathPts = pathItem.bezierPath != null
              ? flattenBezierPath(pathItem.bezierPath!)
              : (pathItem.baseObject.polygons.isNotEmpty
                  ? pathItem.baseObject.polygons.first.outer
                  : const <Point2D>[]);
          if (pathPts.length >= 2) {
            polys = warpPolygonsOntoPath(
              polys,
              pathPts,
              startOffsetMm: nextMeta.pathStartOffsetMm,
              flipSide: nextMeta.flipPathSide,
              originX: nextMeta.originX,
              originY: nextMeta.originY,
            );
          }
        }
      }

      if (_disposed || polys.isEmpty) return false;

      final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;

      if (immediate) {
        _pushUndo();
      } else {
        _currentRevision = ++_revisionSeq;
      }

      final nextItems = List<StudioItem>.from(_items);
      final item = nextItems[idx];
      nextItems[idx] = item.copyWith(
        baseObject: copyStudioObject(
          item.baseObject,
          polygons: polys,
          satinRails: null,
        ),
        textMeta: nextMeta,
      );
      _items = nextItems;
      _rebuildTransformedObjects();
      final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
      final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
      _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
      _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
      _scheduleRegenerate(immediate: immediate);
      return true;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return false;
    }
  }

  /// Detaches editable text metadata while preserving all vector glyph polygons.
  void convertTextToPaths(String id) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return;
    if (_items[idx].textMeta == null) return;
    _pushUndo();
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = nextItems[idx].copyWith(textMeta: null);
    _items = nextItems;
    _safeNotify();
  }

  /// Automatically converts selected unlocked objects into proper two-rail
  /// Satin Columns with smooth mitered corners and cross-rungs via Rust.
  Future<bool> convertSelectedToSatinColumn() async {
    final targets = _items
        .where(
          (i) =>
              !i.excluded &&
              !i.locked &&
              _selectedObjectIds.contains(i.id) &&
              i.baseObject.polygons.isNotEmpty,
        )
        .toList(growable: false);
    if (targets.isEmpty) return false;

    final updates = <String, SatinRails>{};
    try {
      for (final item in targets) {
        final width = item.strokeWidthMm > 0.6
            ? item.strokeWidthMm
            : item.baseObject.params.satinWidthMm;
        final rails = await engine.autoConvertToSatin(
          polygons: item.baseObject.polygons,
          satinWidthMm: width,
        );
        if (_disposed) return false;
        if (rails != null &&
            rails.railA.length >= 2 &&
            rails.railB.length >= 2) {
          updates[item.id] = rails;
        }
      }
      if (updates.isEmpty) return false;

      _pushUndo();
      _items = _items.map((item) {
        final rails = updates[item.id];
        if (rails == null) return item;
        return item.copyWith(
          baseObject: copyStudioObject(
            item.baseObject,
            stitchType: StitchType.satinColumn,
            satinRails: rails,
          ),
          textMeta: null,
          bezierPath: null,
        );
      }).toList();
      _selectedNodeHandle = null;
      _scheduleRegenerate(immediate: true);
      return true;
    } catch (e) {
      _lastError = e.toString();
      _safeNotify();
      return false;
    }
  }

  void beginAngleEdit() {
    if (_angleUndoPushed) return;
    _angleUndoPushed = true;
    _pushUndo();
  }

  void endAngleEdit() {
    if (!_angleUndoPushed) return;
    _angleUndoPushed = false;
    _scheduleRegenerate(immediate: true);
  }

  void updateObjectAngle(
    String id,
    double angleDeg, {
    bool immediate = false,
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    final clamped = angleDeg.clamp(0.0, 180.0);
    if ((_items[idx].baseObject.params.angleDeg - clamped).abs() < 0.05) {
      return;
    }
    if (recordUndo) {
      if (immediate) {
        _pushUndo();
      } else {
        _currentRevision = ++_revisionSeq;
      }
    }
    final nextItems = List<StudioItem>.from(_items);
    final base = nextItems[idx].baseObject;
    nextItems[idx] = nextItems[idx].copyWith(
      baseObject: copyStudioObject(
        base,
        params: copyStitchParams(base.params, angleDeg: clamped),
      ),
    );
    _items = nextItems;
    _scheduleRegenerate(immediate: immediate);
  }

  /// Distributes distinct stitch angles across 2+ selected unlocked objects
  /// (stepping smoothly across `45°`, `135°`, `0°`, `90°`, ...).
  void spreadSelectedAngles() {
    final targets = _items
        .where((i) => !i.excluded && !i.locked && _selectedObjectIds.contains(i.id))
        .toList(growable: false);
    if (targets.length < 2) return;

    const cycle = <double>[45.0, 135.0, 0.0, 90.0];
    final angleById = <String, double>{};
    for (var i = 0; i < targets.length; i++) {
      angleById[targets[i].id] = targets.length <= 4
          ? cycle[i]
          : ((i * 180.0) / targets.length) % 180.0;
    }

    _pushUndo();
    _items = _items.map((item) {
      final angle = angleById[item.id];
      if (angle == null) return item;
      return item.copyWith(
        baseObject: copyStudioObject(
          item.baseObject,
          params: copyStitchParams(item.baseObject.params, angleDeg: angle),
        ),
      );
    }).toList();
    _scheduleRegenerate(immediate: true);
  }

  /// Inserts a cross-rung at the midpoint of the longest segment of `railA`
  /// paired with the nearest point along `railB` so Satin angles can be tuned
  /// interactively in Node Edit mode (`N`).
  bool addSatinAngleRung(String id) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].excluded || _items[idx].locked) return false;
    final sr = _items[idx].baseObject.satinRails;
    if (sr == null || sr.railA.length < 2 || sr.railB.length < 2) return false;

    var bestSeg = 0;
    var bestLenSq = -1.0;
    for (var i = 0; i < sr.railA.length - 1; i++) {
      final a = sr.railA[i];
      final b = sr.railA[i + 1];
      final d2 = (b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y);
      if (d2 > bestLenSq) {
        bestLenSq = d2;
        bestSeg = i;
      }
    }
    if (bestLenSq < 1e-4) return false;

    final a0 = sr.railA[bestSeg];
    final a1 = sr.railA[bestSeg + 1];
    final midA = Point2D(x: (a0.x + a1.x) * 0.5, y: (a0.y + a1.y) * 0.5);

    var bestB = sr.railB.first;
    var bestBD2 = double.infinity;
    for (final bp in sr.railB) {
      final d2 = (bp.x - midA.x) * (bp.x - midA.x) +
          (bp.y - midA.y) * (bp.y - midA.y);
      if (d2 < bestBD2) {
        bestBD2 = d2;
        bestB = bp;
      }
    }
    final dx = bestB.x - midA.x;
    final dy = bestB.y - midA.y;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len < 0.05) return false;
    final ux = dx / len;
    final uy = dy / len;
    const ext = 0.35;
    final rung = Ring2D(
      points: [
        Point2D(x: midA.x - ux * ext, y: midA.y - uy * ext),
        Point2D(x: bestB.x + ux * ext, y: bestB.y + uy * ext),
      ],
    );

    _pushUndo();
    final nextItems = List<StudioItem>.from(_items);
    final base = nextItems[idx].baseObject;
    nextItems[idx] = nextItems[idx].copyWith(
      baseObject: copyStudioObject(
        base,
        satinRails: SatinRails(
          railA: sr.railA,
          railB: sr.railB,
          rungs: [...sr.rungs, rung],
          reverseMode: sr.reverseMode,
        ),
      ),
    );
    _items = nextItems;
    _scheduleRegenerate(immediate: true);
    return true;
  }

  /// Applies a Fabric Auto-Underlay Preset to the selection (when
  /// [selectedOnly] is true and items are selected) or to the whole design.
  void applyFabricPreset(
    FabricPresetId presetId, {
    bool selectedOnly = false,
  }) {
    final preset = FabricPresets.byId(presetId);
    final useSelection = selectedOnly && _selectedObjectIds.isNotEmpty;

    _pushUndo();
    if (!useSelection) {
      _activeFabricPresetId = presetId;
    }
    _items = _items.map((item) {
      if (item.excluded || item.locked) return item;
      if (useSelection && !_selectedObjectIds.contains(item.id)) return item;
      return item.copyWith(
        fabricPresetId: presetId,
        baseObject: copyStudioObject(
          item.baseObject,
          params: preset.applyToParams(item.baseObject.params),
        ),
      );
    }).toList();
    _scheduleRegenerate(immediate: true);
  }

  /// Switches the active thread chart brand; when [convertExisting] is `true`,
  /// remaps every unlocked active object to its perceptually nearest swatch.
  void setActiveThreadBrand(
    ThreadBrand brand, {
    bool convertExisting = false,
  }) {
    if (_activeThreadBrand == brand && !convertExisting) return;
    if (convertExisting) {
      _pushUndo();
      _activeThreadBrand = brand;
      _items = _items.map((item) {
        if (item.excluded || item.locked) return item;
        final mapped = ThreadCharts.findNearest(
          brand,
          item.colorR,
          item.colorG,
          item.colorB,
        );
        return item.copyWith(
          threadBrand: mapped.brand,
          threadCode: mapped.code,
          threadName: mapped.name,
          baseObject: copyStudioObject(
            item.baseObject,
            brotherIndex: mapped.brotherFallbackIndex,
            brotherName: mapped.name,
            colorR: mapped.r,
            colorG: mapped.g,
            colorB: mapped.b,
          ),
        );
      }).toList();
      _scheduleRegenerate(immediate: true);
    } else {
      _activeThreadBrand = brand;
      _currentRevision = ++_revisionSeq;
      _safeNotify();
    }
  }

  void updateObjectThreadSwatch(String id, ThreadSwatch swatch) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    _pushUndo();
    final nextItems = List<StudioItem>.from(_items);
    final base = nextItems[idx].baseObject;
    nextItems[idx] = nextItems[idx].copyWith(
      threadBrand: swatch.brand,
      threadCode: swatch.code,
      threadName: swatch.name,
      baseObject: copyStudioObject(
        base,
        brotherIndex: swatch.brotherFallbackIndex,
        brotherName: swatch.name,
        colorR: swatch.r,
        colorG: swatch.g,
        colorB: swatch.b,
      ),
    );
    _items = nextItems;
    _syncActiveColorwayFromItems();
    _scheduleRegenerate(immediate: true);
  }

  void batchUpdateSelectedThreadSwatch(ThreadSwatch swatch) {
    if (_selectedObjectIds.isEmpty) return;
    _pushUndo();
    _items = _items.map((item) {
      if (!item.excluded && !item.locked && _selectedObjectIds.contains(item.id)) {
        return item.copyWith(
          threadBrand: swatch.brand,
          threadCode: swatch.code,
          threadName: swatch.name,
          baseObject: copyStudioObject(
            item.baseObject,
            brotherIndex: swatch.brotherFallbackIndex,
            brotherName: swatch.name,
            colorR: swatch.r,
            colorG: swatch.g,
            colorB: swatch.b,
          ),
        );
      }
      return item;
    }).toList();
    _syncActiveColorwayFromItems();
    _scheduleRegenerate(immediate: true);
  }

  Map<String, ColorwaySwatchOverride> _captureColorwaySwatches() {
    final map = <String, ColorwaySwatchOverride>{};
    for (final item in _items) {
      if (!item.excluded) {
        map[item.id] = ColorwaySwatchOverride.fromSwatch(item.threadSwatch);
      }
    }
    return map;
  }

  void _syncActiveColorwayFromItems() {
    if (_activeColorwayId == null) return;
    final idx = _colorways.indexWhere((c) => c.id == _activeColorwayId);
    if (idx < 0) return;
    final next = List<StudioColorway>.from(_colorways);
    next[idx] = next[idx].copyWith(
      swatchesByObjectId: _captureColorwaySwatches(),
    );
    _colorways = next;
  }

  /// Saves the current active items' thread colors as a named [StudioColorway].
  void saveCurrentAsColorway(String name, {bool isDarkGarment = false}) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;
    _pushUndo();
    final next = List<StudioColorway>.from(_colorways);
    if (next.isEmpty && trimmed.toLowerCase() != 'original') {
      next.add(
        StudioColorway(
          id: 'cw_${++_colorwayCounter}',
          name: 'Original',
          swatchesByObjectId: _captureColorwaySwatches(),
          isDarkGarment: !_lightFabric,
        ),
      );
    }
    final cw = StudioColorway(
      id: 'cw_${++_colorwayCounter}',
      name: trimmed,
      swatchesByObjectId: _captureColorwaySwatches(),
      isDarkGarment: isDarkGarment,
    );
    next.add(cw);
    _colorways = next;
    _activeColorwayId = cw.id;
    _safeNotify();
  }

  /// Creates and immediately activates a Light Garment or Dark Garment colorway
  /// without duplicating the project file.
  void createGarmentColorway({
    required bool darkGarment,
    required String name,
  }) {
    _pushUndo();
    final next = List<StudioColorway>.from(_colorways);
    if (next.isEmpty) {
      next.add(
        StudioColorway(
          id: 'cw_${++_colorwayCounter}',
          name: 'Original',
          swatchesByObjectId: _captureColorwaySwatches(),
          isDarkGarment: !_lightFabric,
        ),
      );
    }

    final swatches = <String, ColorwaySwatchOverride>{};
    final brand = _activeThreadBrand;
    final lightThread = ThreadCharts.findNearest(brand, 244, 244, 240);
    final darkThread = ThreadCharts.findNearest(brand, 15, 15, 15);

    final nextItems = _items.map((item) {
      if (item.excluded) return item;
      final lum = 0.2126 * item.colorR + 0.7152 * item.colorG + 0.0722 * item.colorB;
      var target = item.threadSwatch;
      if (darkGarment && lum < 55.0) {
        target = lightThread;
      } else if (!darkGarment && lum > 215.0 && item.baseObject.isDarkOutline) {
        target = darkThread;
      }
      swatches[item.id] = ColorwaySwatchOverride.fromSwatch(target);
      if (item.locked) return item;
      return item.copyWith(
        threadBrand: target.brand,
        threadCode: target.code,
        threadName: target.name,
        baseObject: copyStudioObject(
          item.baseObject,
          brotherIndex: target.brotherFallbackIndex,
          brotherName: target.name,
          colorR: target.r,
          colorG: target.g,
          colorB: target.b,
        ),
      );
    }).toList();

    final cw = StudioColorway(
      id: 'cw_${++_colorwayCounter}',
      name: name.trim().isEmpty
          ? (darkGarment ? 'Dark Garment' : 'Light Garment')
          : name.trim(),
      swatchesByObjectId: swatches,
      isDarkGarment: darkGarment,
    );
    next.add(cw);
    _colorways = next;
    _activeColorwayId = cw.id;
    _items = nextItems;
    _lightFabric = !darkGarment;
    _scheduleRegenerate(immediate: true);
  }

  /// Switches the project to an existing named [StudioColorway].
  void applyColorway(String colorwayId) {
    final idx = _colorways.indexWhere((c) => c.id == colorwayId);
    if (idx < 0) return;
    final cw = _colorways[idx];
    _pushUndo();
    _activeColorwayId = cw.id;
    _lightFabric = !cw.isDarkGarment;
    _items = _items.map((item) {
      if (item.excluded || item.locked) return item;
      final ov = cw.swatchesByObjectId[item.id];
      if (ov == null) return item;
      return item.copyWith(
        threadBrand: ov.brand,
        threadCode: ov.code,
        threadName: ov.name,
        baseObject: copyStudioObject(
          item.baseObject,
          brotherIndex: ov.brotherIndex,
          brotherName: ov.name,
          colorR: ov.r,
          colorG: ov.g,
          colorB: ov.b,
        ),
      );
    }).toList();
    _scheduleRegenerate(immediate: true);
  }

  /// Removes a saved colorway from the project.
  void deleteColorway(String colorwayId) {
    final idx = _colorways.indexWhere((c) => c.id == colorwayId);
    if (idx < 0) return;
    _pushUndo();
    final next = List<StudioColorway>.from(_colorways)..removeAt(idx);
    _colorways = next;
    if (_activeColorwayId == colorwayId) {
      _activeColorwayId = next.isNotEmpty ? next.first.id : null;
    }
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Vector-mode Live Stroke & Fill Appearance Controls (non-destructive)
  // ---------------------------------------------------------------------------

  bool _appearanceUndoPushed = false;

  void beginAppearanceEdit() {
    if (_appearanceUndoPushed) return;
    _appearanceUndoPushed = true;
    _pushUndo();
  }

  void endAppearanceEdit() {
    _appearanceUndoPushed = false;
  }

  void updateObjectFillEnabled(String id, bool hasFill) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    if (_items[idx].hasFill == hasFill) return;
    _pushUndo();
    final item = _items[idx];
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(
      hasFill: hasFill,
      baseObject: copyStudioObject(item.baseObject, hasFill: hasFill),
    );
    _items = nextItems;
    _rebuildTransformedObjects();
    _safeNotify();
  }

  void updateObjectStroke(
    String id, {
    int? strokeColorIndex,
    bool clearStroke = false,
    double? strokeWidthMm,
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx < 0 || _items[idx].locked) return;
    final item = _items[idx];
    final nextColorIdx =
        clearStroke ? null : (strokeColorIndex ?? item.strokeColorIndex);
    final nextWidth = clearStroke
        ? 0.0
        : (strokeWidthMm ?? item.strokeWidthMm).clamp(0.0, 20.0);
    if (nextColorIdx == item.strokeColorIndex &&
        (nextWidth - item.strokeWidthMm).abs() < 1e-4) {
      return;
    }
    if (recordUndo) {
      _pushUndo();
    } else {
      _currentRevision = ++_revisionSeq;
    }
    final nextItems = List<StudioItem>.from(_items);
    nextItems[idx] = item.copyWith(
      strokeColorIndex: nextColorIdx,
      strokeWidthMm: nextWidth,
      baseObject: copyStudioObject(
        item.baseObject,
        strokeColorIndex: nextColorIdx,
        strokeWidthMm: nextWidth,
      ),
    );
    _items = nextItems;
    _rebuildTransformedObjects();
    _safeNotify();
  }

  void batchUpdateSelectedFillEnabled(bool hasFill) {
    final targets = _items.any(
      (i) => !i.excluded && !i.locked && _selectedObjectIds.contains(i.id),
    );
    if (!targets) return;
    _pushUndo();
    _items = _items.map((item) {
      if (!item.excluded && !item.locked && _selectedObjectIds.contains(item.id)) {
        return item.copyWith(
          hasFill: hasFill,
          baseObject: copyStudioObject(item.baseObject, hasFill: hasFill),
        );
      }
      return item;
    }).toList();
    _rebuildTransformedObjects();
    _safeNotify();
  }

  void batchUpdateSelectedStroke({
    int? strokeColorIndex,
    bool clearStroke = false,
    double? strokeWidthMm,
    bool recordUndo = true,
  }) {
    final targets = _items.any(
      (i) => !i.excluded && !i.locked && _selectedObjectIds.contains(i.id),
    );
    if (!targets) return;
    if (recordUndo) {
      _pushUndo();
    } else {
      _currentRevision = ++_revisionSeq;
    }
    _items = _items.map((item) {
      if (!item.excluded && !item.locked && _selectedObjectIds.contains(item.id)) {
        final nextColorIdx =
            clearStroke ? null : (strokeColorIndex ?? item.strokeColorIndex);
        final nextWidth = clearStroke
            ? 0.0
            : (strokeWidthMm ?? item.strokeWidthMm).clamp(0.0, 20.0);
        return item.copyWith(
          strokeColorIndex: nextColorIdx,
          strokeWidthMm: nextWidth,
          baseObject: copyStudioObject(
            item.baseObject,
            strokeColorIndex: nextColorIdx,
            strokeWidthMm: nextWidth,
          ),
        );
      }
      return item;
    }).toList();
    _rebuildTransformedObjects();
    _safeNotify();
  }

  /// Applies [angleDeg] (`0°–180°`) to every unlocked selected object.
  void batchUpdateSelectedAngle(
    double angleDeg, {
    bool immediate = false,
    bool recordUndo = true,
  }) {
    if (_selectedObjectIds.isEmpty) return;
    final clamped = angleDeg.clamp(0.0, 180.0);
    final hasTarget = _items.any(
      (i) => !i.excluded && !i.locked && _selectedObjectIds.contains(i.id),
    );
    if (!hasTarget) return;
    if (recordUndo) {
      if (immediate) {
        _pushUndo();
      } else {
        _currentRevision = ++_revisionSeq;
      }
    }
    _items = _items.map((item) {
      if (!item.excluded && !item.locked && _selectedObjectIds.contains(item.id)) {
        return item.copyWith(
          baseObject: copyStudioObject(
            item.baseObject,
            params: copyStitchParams(item.baseObject.params, angleDeg: clamped),
          ),
        );
      }
      return item;
    }).toList();
    _scheduleRegenerate(immediate: immediate);
  }

  // ---------------------------------------------------------------------------
  // Vector Mode Transform, Align & Group Operations
  // ---------------------------------------------------------------------------

  void flipSelectedObjects({required bool horizontal}) {
    final unlocked = selectedItems.where((i) => !i.locked).toList();
    if (unlocked.isEmpty) return;
    final b = computeObjectsBounds(
      unlocked.map((i) => i.baseObject).toList(growable: false),
    );
    final pivotX = (b.minX + b.maxX) * 0.5;
    final pivotY = (b.minY + b.maxY) * 0.5;

    _pushUndo();
    final unlockedIds = unlocked.map((i) => i.id).toSet();
    _items = _items.map((item) {
      if (!unlockedIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: flipStudioObject(
          item.baseObject,
          pivotX: pivotX,
          pivotY: pivotY,
          horizontal: horizontal,
        ),
        bezierPath: item.bezierPath == null
            ? null
            : flipBezierPath(
                item.bezierPath!,
                pivotX: pivotX,
                pivotY: pivotY,
                horizontal: horizontal,
              ),
        textMeta: item.textMeta?.flip(
          pivotX: pivotX,
          pivotY: pivotY,
          horizontal: horizontal,
        ),
        rectMeta: item.rectMeta?.flip(
          pivotX: pivotX,
          pivotY: pivotY,
          horizontal: horizontal,
        ),
      );
    }).toList();
    _scheduleRegenerate(immediate: true);
  }

  void alignSelectedObjects(VectorAlignment alignment) {
    final selected = selectedItems;
    final unlocked = selected.where((i) => !i.locked).toList();
    if (unlocked.isEmpty) return;

    final refPool = selected.length >= 2 ? selected : activeItems;
    final refBounds = computeObjectsBounds(
      refPool.map((i) => i.baseObject).toList(growable: false),
    );
    final refCx = (refBounds.minX + refBounds.maxX) * 0.5;
    final refCy = (refBounds.minY + refBounds.maxY) * 0.5;

    final deltas = <String, ({double dx, double dy})>{};
    var anyMoved = false;
    for (final item in unlocked) {
      final b = objectBounds(item.baseObject);
      final cx = (b.minX + b.maxX) * 0.5;
      final cy = (b.minY + b.maxY) * 0.5;
      var dx = 0.0;
      var dy = 0.0;
      switch (alignment) {
        case VectorAlignment.left:
          dx = refBounds.minX - b.minX;
        case VectorAlignment.centerHorizontal:
          dx = refCx - cx;
        case VectorAlignment.right:
          dx = refBounds.maxX - b.maxX;
        case VectorAlignment.top:
          dy = refBounds.minY - b.minY;
        case VectorAlignment.centerVertical:
          dy = refCy - cy;
        case VectorAlignment.bottom:
          dy = refBounds.maxY - b.maxY;
      }
      if (dx.abs() > 1e-4 || dy.abs() > 1e-4) {
        anyMoved = true;
      }
      deltas[item.id] = (dx: dx, dy: dy);
    }
    if (!anyMoved) return;

    final oldCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final oldCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _pushUndo();
    _items = _items.map((item) {
      final d = deltas[item.id];
      if (d == null) return item;
      return item.copyWith(
        baseObject: translateStudioObject(item.baseObject, d.dx, d.dy),
        bezierPath: item.bezierPath == null
            ? null
            : translateBezierPath(item.bezierPath!, d.dx, d.dy),
        textMeta: item.textMeta?.translate(d.dx, d.dy),
        rectMeta: item.rectMeta?.translate(d.dx, d.dy),
      );
    }).toList();
    _rebuildTransformedObjects();
    final newCx = (_activeBounds.minX + _activeBounds.maxX) * 0.5;
    final newCy = (_activeBounds.minY + _activeBounds.maxY) * 0.5;
    _offsetXMm = (_offsetXMm + (newCx - oldCx)).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + (newCy - oldCy)).clamp(-200.0, 200.0);
    _scheduleRegenerate(immediate: true);
  }

  void groupSelectedObjects() {
    final selected = selectedItems;
    if (selected.length < 2) return;
    _pushUndo();
    final gid = 'G${++_groupCounter}';
    final selIds = selected.map((i) => i.id).toSet();
    final active = activeItems;
    final excluded = excludedItems;

    final firstSelIdx = active.indexWhere((i) => selIds.contains(i.id));
    final grouped = active
        .where((i) => selIds.contains(i.id))
        .map((i) => i.copyWith(groupId: gid))
        .toList(growable: false);
    final before = active
        .take(firstSelIdx)
        .where((i) => !selIds.contains(i.id))
        .toList(growable: false);
    final after = active
        .skip(firstSelIdx)
        .where((i) => !selIds.contains(i.id))
        .toList(growable: false);

    _items = [...before, ...grouped, ...after, ...excluded];
    _scheduleRegenerate(immediate: true);
  }

  void ungroupSelectedObjects() {
    final gids = selectedItems
        .map((i) => i.groupId)
        .whereType<String>()
        .toSet();
    if (gids.isEmpty) return;
    _pushUndo();
    _items = _items
        .map((item) =>
            gids.contains(item.groupId) ? item.copyWith(groupId: null) : item)
        .toList();
    _safeNotify();
  }

  void selectGroup(String groupId) {
    final ids = _items
        .where((i) => !i.excluded && i.groupId == groupId)
        .map((i) => i.id)
        .toSet();
    if (ids.isEmpty) return;
    _selectedObjectIds = ids;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Document Sizing, Rotation & Hoop Offset
  // ---------------------------------------------------------------------------

  void setLockAspectRatio(bool lock) {
    if (_lockAspectRatio == lock) return;
    _lockAspectRatio = lock;
    _safeNotify();
  }

  void setPhysicalSize({
    double? widthMm,
    double? heightMm,
    bool immediate = true,
  }) {
    final aspect = _baseWidthMm > 1e-4 ? _baseHeightMm / _baseWidthMm : 1.0;
    var nextW = _targetWidthMm;
    var nextH = _targetHeightMm;

    if (widthMm != null) {
      nextW = widthMm.clamp(5.0, 360.0);
      if (_lockAspectRatio) {
        nextH = (nextW * aspect).clamp(5.0, 360.0);
      }
    } else if (heightMm != null) {
      nextH = heightMm.clamp(5.0, 360.0);
      if (_lockAspectRatio && aspect > 1e-4) {
        nextW = (nextH / aspect).clamp(5.0, 360.0);
      }
    }

    if ((nextW - _targetWidthMm).abs() < 0.01 &&
        (nextH - _targetHeightMm).abs() < 0.01) {
      return;
    }
    if (immediate) {
      _pushUndo();
    } else {
      _currentRevision = ++_revisionSeq;
    }
    _targetWidthMm = nextW;
    _targetHeightMm = nextH;
    _traceConfig = copyTraceConfig(_traceConfig, targetWidthMm: nextW);
    _scheduleRegenerate(immediate: immediate);
  }

  void setRotationDeg(double deg, {bool immediate = false}) {
    final normalized = deg % 360.0;
    if ((normalized - _rotationDeg).abs() < 0.01) return;
    if (immediate) {
      _pushUndo();
    } else {
      _currentRevision = ++_revisionSeq;
    }
    _rotationDeg = normalized;
    _scheduleRegenerate(immediate: immediate);
  }

  void beginDragOffset() {
    if (_isDraggingOffset) return;
    _isDraggingOffset = true;
    _pushUndo();
  }

  void updateDragOffset(double dxMm, double dyMm) {
    _offsetXMm = (_offsetXMm + dxMm).clamp(-200.0, 200.0);
    _offsetYMm = (_offsetYMm + dyMm).clamp(-200.0, 200.0);
    _safeNotify();
  }

  void endDragOffset() {
    _isDraggingOffset = false;
  }

  void centerInHoop() {
    if (_offsetXMm.abs() < 0.01 && _offsetYMm.abs() < 0.01) return;
    _pushUndo();
    _offsetXMm = 0.0;
    _offsetYMm = 0.0;
    _safeNotify();
  }

  void setDesignLabel(String label) {
    final sanitized = sanitizeDesignLabel(label);
    if (sanitized == _designLabel) return;
    _designLabel = sanitized;
    _currentRevision = ++_revisionSeq;
    _safeNotify();
  }

  // ---------------------------------------------------------------------------
  // Export, Project Save/Open (.ostitch) & Reset
  // ---------------------------------------------------------------------------

  Future<Uint8List> exportPesBytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportPes(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportDstBytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportDst(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportJefBytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportJef(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportExpBytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportExp(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportVp3Bytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportVp3(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportXxxBytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportXxx(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportHusBytes() async {
    final plan = _stitchPlan;
    if (plan == null || plan.totalStitches == 0) {
      throw StateError('No stitches generated to export.');
    }
    return engine.exportHus(
      plan: plan,
      label: _designLabel,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
    );
  }

  Future<Uint8List> exportPngBytes({
    double scale = 2.0,
    bool transparentBackground = true,
    bool renderStitches = false,
  }) {
    return exportDesignToPngBytes(
      items: _items,
      transformedObjects: visibleTransformedObjects,
      stitchPlan: _stitchPlan,
      scale: scale,
      transparentBackground: transparentBackground,
      renderStitches: renderStitches,
    );
  }

  Future<String> exportSvgText() async {
    final objs = visibleTransformedObjects;
    if (objs.isEmpty) {
      throw StateError('No visible vector objects to export as SVG.');
    }
    if (hasAdvancedSvgAppearance(_items)) {
      return exportAppearanceAwareSvg(
        items: _items,
        transformedObjects: objs,
        label: _designLabel,
      );
    }
    return engine.exportSvg(objects: objs, label: _designLabel);
  }

  // ---------------------------------------------------------------------------
  // Group 1 — Appearance & Color Parity (Stroke Style, Stack, Gradients,
  // Opacity/Blend Modes, Linked Document Swatches + .GPL/.ASE)
  // ---------------------------------------------------------------------------

  void updateObjectStrokeStyle(
    String objectId, {
    VectorStrokeCap? strokeCap,
    VectorStrokeJoin? strokeJoin,
    VectorStrokeAlign? strokeAlign,
    List<double>? strokeDashPattern,
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    if (recordUndo) _pushUndo();
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(
      strokeCap: strokeCap,
      strokeJoin: strokeJoin,
      strokeAlign: strokeAlign,
      strokeDashPattern: strokeDashPattern,
    );
    _items = next;
    _safeNotify();
  }

  void batchUpdateSelectedStrokeStyle({
    VectorStrokeCap? strokeCap,
    VectorStrokeJoin? strokeJoin,
    VectorStrokeAlign? strokeAlign,
    List<double>? strokeDashPattern,
    bool recordUndo = true,
  }) {
    final targetIds = selectedItems
        .where((i) => !i.locked)
        .map((i) => i.id)
        .toSet();
    if (targetIds.isEmpty) return;
    if (recordUndo) _pushUndo();
    _items = _items
        .map(
          (item) => targetIds.contains(item.id)
              ? item.copyWith(
                  strokeCap: strokeCap,
                  strokeJoin: strokeJoin,
                  strokeAlign: strokeAlign,
                  strokeDashPattern: strokeDashPattern,
                )
              : item,
        )
        .toList();
    _safeNotify();
  }

  void updateObjectOpacity(
    String objectId,
    double opacity, {
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final clamped = opacity.clamp(0.0, 1.0);
    if ((_items[idx].opacity - clamped).abs() < 1e-4) return;
    if (recordUndo) _pushUndo();
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(opacity: clamped);
    _items = next;
    _safeNotify();
  }

  void batchUpdateSelectedOpacity(double opacity, {bool recordUndo = true}) {
    final targetIds = selectedItems
        .where((i) => !i.locked)
        .map((i) => i.id)
        .toSet();
    if (targetIds.isEmpty) return;
    final clamped = opacity.clamp(0.0, 1.0);
    if (recordUndo) _pushUndo();
    _items = _items
        .map(
          (item) => targetIds.contains(item.id)
              ? item.copyWith(opacity: clamped)
              : item,
        )
        .toList();
    _safeNotify();
  }

  void updateObjectBlendMode(
    String objectId,
    VectorBlendMode mode, {
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked || _items[idx].blendMode == mode) return;
    if (recordUndo) _pushUndo();
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(blendMode: mode);
    _items = next;
    _safeNotify();
  }

  void batchUpdateSelectedBlendMode(
    VectorBlendMode mode, {
    bool recordUndo = true,
  }) {
    final targetIds = selectedItems
        .where((i) => !i.locked)
        .map((i) => i.id)
        .toSet();
    if (targetIds.isEmpty) return;
    if (recordUndo) _pushUndo();
    _items = _items
        .map(
          (item) => targetIds.contains(item.id)
              ? item.copyWith(blendMode: mode)
              : item,
        )
        .toList();
    _safeNotify();
  }

  List<AppearanceStackEntry> _ensureSeededAppearanceStack(StudioItem item) {
    if (item.appearanceStack.isNotEmpty) {
      return List<AppearanceStackEntry>.from(item.appearanceStack);
    }
    final seeded = <AppearanceStackEntry>[];
    if (item.hasFill) {
      seeded.add(
        AppearanceStackEntry(
          id: 'ap_${++_appearanceCounter}',
          kind: AppearanceEntryKind.fill,
          colorArgb: item.argb,
          brotherIndex: item.brotherIndex,
          gradient: item.fillGradient,
          linkedSwatchId: item.linkedSwatchId,
        ),
      );
    }
    if (item.hasStroke) {
      final sc = BrotherPalette.byIndex(item.strokeColorIndex!);
      seeded.add(
        AppearanceStackEntry(
          id: 'ap_${++_appearanceCounter}',
          kind: AppearanceEntryKind.stroke,
          colorArgb: sc.argb,
          brotherIndex: sc.index,
          strokeWidthMm: item.strokeWidthMm,
          strokeCap: item.strokeCap,
          strokeJoin: item.strokeJoin,
          strokeAlign: item.strokeAlign,
          dashPattern: item.strokeDashPattern,
        ),
      );
    }
    return seeded;
  }

  void addAppearanceEntry(
    String objectId,
    AppearanceEntryKind kind, {
    int? colorArgb,
    int? brotherIndex,
    double strokeWidthMm = 0.8,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    _pushUndo();
    final item = _items[idx];
    final stack = _ensureSeededAppearanceStack(item);
    final bi = (brotherIndex ??
            (kind == AppearanceEntryKind.stroke ? 20 : item.brotherIndex))
        .clamp(1, 64);
    final argb = colorArgb ?? BrotherPalette.byIndex(bi).argb;
    stack.add(
      AppearanceStackEntry(
        id: 'ap_${++_appearanceCounter}',
        kind: kind,
        colorArgb: argb,
        brotherIndex: bi,
        strokeWidthMm: strokeWidthMm.clamp(0.1, 20.0),
        strokeCap: item.strokeCap,
        strokeJoin: item.strokeJoin,
        strokeAlign: item.strokeAlign,
      ),
    );
    final next = List<StudioItem>.from(_items);
    next[idx] = item.copyWith(appearanceStack: stack);
    _items = next;
    _safeNotify();
  }

  void removeAppearanceEntry(String objectId, String entryId) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final item = _items[idx];
    final stack = item.appearanceStack.where((e) => e.id != entryId).toList();
    if (stack.length == item.appearanceStack.length) return;
    _pushUndo();
    final next = List<StudioItem>.from(_items);
    next[idx] = item.copyWith(appearanceStack: stack);
    _items = next;
    _safeNotify();
  }

  void toggleAppearanceEntryVisibility(String objectId, String entryId) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final item = _items[idx];
    final ei = item.appearanceStack.indexWhere((e) => e.id == entryId);
    if (ei < 0) return;
    _pushUndo();
    final stack = List<AppearanceStackEntry>.from(item.appearanceStack);
    stack[ei] = stack[ei].copyWith(visible: !stack[ei].visible);
    final next = List<StudioItem>.from(_items);
    next[idx] = item.copyWith(appearanceStack: stack);
    _items = next;
    _safeNotify();
  }

  void reorderAppearanceEntry(String objectId, int oldIndex, int newIndex) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final item = _items[idx];
    final stack = List<AppearanceStackEntry>.from(item.appearanceStack);
    if (oldIndex < 0 || oldIndex >= stack.length) return;
    final target = newIndex.clamp(0, stack.length - 1);
    if (target == oldIndex) return;
    _pushUndo();
    final moved = stack.removeAt(oldIndex);
    stack.insert(target, moved);
    final next = List<StudioItem>.from(_items);
    next[idx] = item.copyWith(appearanceStack: stack);
    _items = next;
    _safeNotify();
  }

  void updateAppearanceEntry(
    String objectId,
    AppearanceStackEntry updated, {
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final item = _items[idx];
    final ei = item.appearanceStack.indexWhere((e) => e.id == updated.id);
    if (ei < 0) return;
    if (recordUndo) _pushUndo();
    final stack = List<AppearanceStackEntry>.from(item.appearanceStack);
    stack[ei] = updated;
    final next = List<StudioItem>.from(_items);
    next[idx] = item.copyWith(appearanceStack: stack);
    _items = next;
    _safeNotify();
  }

  void setObjectGradient(
    String objectId,
    VectorGradient? gradient, {
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    if (recordUndo) _pushUndo();
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(
      fillGradient: gradient,
      hasFill: gradient != null ? true : next[idx].hasFill,
    );
    _items = next;
    _safeNotify();
  }

  void updateGradientStop(
    String objectId,
    int stopIndex,
    GradientStop updated, {
    bool recordUndo = true,
  }) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final grad = _items[idx].fillGradient;
    if (grad == null || stopIndex < 0 || stopIndex >= grad.stops.length) return;
    if (recordUndo) _pushUndo();
    final stops = List<GradientStop>.from(grad.stops);
    stops[stopIndex] = updated;
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(fillGradient: grad.copyWith(stops: stops));
    _items = next;
    _safeNotify();
  }

  void addGradientStop(String objectId, {double offset = 0.5}) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final grad = _items[idx].fillGradient;
    if (grad == null) return;
    _pushUndo();
    final clamped = offset.clamp(0.0, 1.0);
    final argb = grad.sampleArgb(clamped);
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    final bi = ThreadCharts.findNearestBrotherIndexLab(r, g, b);
    final stops = [
      ...grad.stops,
      GradientStop(offset: clamped, argb: argb, brotherIndex: bi),
    ]..sort((a, b) => a.offset.compareTo(b.offset));
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(fillGradient: grad.copyWith(stops: stops));
    _items = next;
    _safeNotify();
  }

  void removeGradientStop(String objectId, int stopIndex) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final grad = _items[idx].fillGradient;
    if (grad == null ||
        grad.stops.length <= 2 ||
        stopIndex < 0 ||
        stopIndex >= grad.stops.length) {
      return;
    }
    _pushUndo();
    final stops = List<GradientStop>.from(grad.stops)..removeAt(stopIndex);
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(fillGradient: grad.copyWith(stops: stops));
    _items = next;
    _safeNotify();
  }

  /// Quantizes a smooth gradient into discrete embroidery thread stops so the
  /// design preview reflects real stitch-thread color bands.
  void quantizeGradientToStitchBands(String objectId, {int bands = 3}) {
    final idx = _items.indexWhere((i) => i.id == objectId && !i.excluded);
    if (idx < 0 || _items[idx].locked) return;
    final grad = _items[idx].fillGradient;
    if (grad == null) return;
    _pushUndo();
    final quantized = grad.quantizeStopsToBands(bands);
    final next = List<StudioItem>.from(_items);
    next[idx] = next[idx].copyWith(
      fillGradient: grad.copyWith(stops: quantized),
    );
    _items = next;
    _safeNotify();
  }

  DocumentSwatch addDocumentSwatch({
    required String name,
    required int r,
    required int g,
    required int b,
    bool isGlobal = true,
  }) {
    _pushUndo();
    final cr = r.clamp(0, 255);
    final cg = g.clamp(0, 255);
    final cb = b.clamp(0, 255);
    final swatch = DocumentSwatch(
      id: 'sw_${++_swatchCounter}',
      name: name.trim().isEmpty ? 'Swatch $_swatchCounter' : name.trim(),
      r: cr,
      g: cg,
      b: cb,
      isGlobal: isGlobal,
      brotherIndex: ThreadCharts.findNearestBrotherIndexLab(cr, cg, cb),
    );
    _documentSwatches = [..._documentSwatches, swatch];
    _safeNotify();
    return swatch;
  }

  /// Updates a document swatch; when [isGlobal] is true, propagates the new RGB
  /// and nearest Brother thread index to every linked object and stack entry.
  Future<void> updateDocumentSwatch(
    String swatchId, {
    String? name,
    int? r,
    int? g,
    int? b,
    bool? isGlobal,
  }) async {
    final idx = _documentSwatches.indexWhere((s) => s.id == swatchId);
    if (idx < 0) return;
    _pushUndo();
    final updated = _documentSwatches[idx].copyWith(
      name: name,
      r: r,
      g: g,
      b: b,
      isGlobal: isGlobal,
    );
    final nextSwatches = List<DocumentSwatch>.from(_documentSwatches);
    nextSwatches[idx] = updated;
    _documentSwatches = nextSwatches;

    var touchedObjects = false;
    if (updated.isGlobal) {
      final brotherMatch = BrotherPalette.byIndex(updated.resolvedBrotherIndex);
      _items = _items.map((item) {
        var cur = item;
        if (item.linkedSwatchId == swatchId) {
          touchedObjects = true;
          cur = cur.copyWith(
            baseObject: copyStudioObject(
              item.baseObject,
              brotherIndex: brotherMatch.index,
              brotherName: brotherMatch.name,
              colorR: updated.r,
              colorG: updated.g,
              colorB: updated.b,
            ),
            threadBrand: ThreadBrand.brother,
            threadCode: '${brotherMatch.index}',
            threadName: updated.name,
          );
        }
        if (cur.appearanceStack.any((e) => e.linkedSwatchId == swatchId)) {
          cur = cur.copyWith(
            appearanceStack: cur.appearanceStack
                .map(
                  (e) => e.linkedSwatchId == swatchId
                      ? e.copyWith(
                          colorArgb: updated.argb,
                          brotherIndex: brotherMatch.index,
                        )
                      : e,
                )
                .toList(growable: false),
          );
        }
        return cur;
      }).toList();
    }

    if (touchedObjects) {
      _rebuildTransformedObjects();
      _safeNotify();
      await regenerateStitches(immediate: true);
    } else {
      _safeNotify();
    }
  }

  void deleteDocumentSwatch(String swatchId) {
    final before = _documentSwatches.length;
    final nextSwatches =
        _documentSwatches.where((s) => s.id != swatchId).toList();
    if (nextSwatches.length == before) return;
    _pushUndo();
    _documentSwatches = nextSwatches;
    _items = _items
        .map(
          (item) => item.linkedSwatchId == swatchId
              ? item.copyWith(linkedSwatchId: null)
              : item,
        )
        .toList();
    _safeNotify();
  }

  Future<void> applyDocumentSwatchToSelection(String swatchId) async {
    final swIdx = _documentSwatches.indexWhere((s) => s.id == swatchId);
    if (swIdx < 0) return;
    final sw = _documentSwatches[swIdx];
    final targetIds = selectedItems
        .where((i) => !i.locked)
        .map((i) => i.id)
        .toSet();
    if (targetIds.isEmpty) return;
    _pushUndo();
    final bc = BrotherPalette.byIndex(sw.resolvedBrotherIndex);
    _items = _items.map((item) {
      if (!targetIds.contains(item.id)) return item;
      return item.copyWith(
        baseObject: copyStudioObject(
          item.baseObject,
          brotherIndex: bc.index,
          brotherName: bc.name,
          colorR: sw.r,
          colorG: sw.g,
          colorB: sw.b,
        ),
        threadBrand: ThreadBrand.brother,
        threadCode: '${bc.index}',
        threadName: sw.name,
        linkedSwatchId: sw.isGlobal ? sw.id : null,
        hasFill: true,
      );
    }).toList();
    _rebuildTransformedObjects();
    _safeNotify();
    await regenerateStitches(immediate: true);
  }

  int importPaletteBytes(Uint8List bytes, {required String fileName}) {
    final lower = fileName.toLowerCase();
    final imported = lower.endsWith('.ase')
        ? parseAsePalette(bytes, idPrefix: 'sw_ase_${++_swatchCounter}')
        : parseGplPalette(
            utf8.decode(bytes, allowMalformed: true),
            idPrefix: 'sw_gpl_${++_swatchCounter}',
          );
    if (imported.isEmpty) return 0;
    _pushUndo();
    final merged = List<DocumentSwatch>.from(_documentSwatches);
    for (final s in imported) {
      merged.add(s.copyWith(id: 'sw_${++_swatchCounter}'));
    }
    _documentSwatches = merged;
    _safeNotify();
    return imported.length;
  }

  String exportPaletteGpl() => exportGplPalette(
        _documentSwatches,
        name: _designLabel,
      );

  Uint8List exportPaletteAse() => exportAsePalette(_documentSwatches);

  // ---------------------------------------------------------------------------
  // Group 2 — Nested Layers, Isolation Mode, Artboards, Numeric Bounds,
  // Ruler Guides, Snap-to-Segment, Wireframe Mode & Navigator Minimap
  // ---------------------------------------------------------------------------

  bool _isLayerInSubtree(String? candidateId, String rootId) {
    var cur = candidateId;
    final seen = <String>{};
    while (cur != null && seen.add(cur)) {
      if (cur == rootId) return true;
      StudioLayer? found;
      for (final l in _layers) {
        if (l.id == cur) {
          found = l;
          break;
        }
      }
      cur = found?.parentLayerId;
    }
    return false;
  }

  /// Returns whether [item] is effectively visible after ancestor layer toggles.
  bool isItemEffectivelyVisible(StudioItem item) {
    if (item.excluded || !item.visible) return false;
    var cur = item.layerId;
    final seen = <String>{};
    while (cur != null && seen.add(cur)) {
      StudioLayer? layer;
      for (final l in _layers) {
        if (l.id == cur) {
          layer = l;
          break;
        }
      }
      if (layer == null) break;
      if (!layer.visible) return false;
      cur = layer.parentLayerId;
    }
    return true;
  }

  /// Returns whether [item] belongs to the currently isolated group/layer.
  bool isItemInIsolation(StudioItem item) {
    if (!isInIsolationMode) return true;
    if (_isolatedGroupId != null) return item.groupId == _isolatedGroupId;
    if (_isolatedLayerId != null) {
      return _isLayerInSubtree(item.layerId, _isolatedLayerId!);
    }
    return true;
  }

  StudioLayer createLayer({
    String? name,
    String? parentLayerId,
    int colorTagArgb = 0xFF3B82F6,
  }) {
    _pushUndo();
    final layer = StudioLayer(
      id: 'layer_${++_layerCounter}',
      name: (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : 'Layer $_layerCounter',
      parentLayerId: parentLayerId,
      colorTagArgb: colorTagArgb,
    );
    _layers = [..._layers, layer];
    _safeNotify();
    return layer;
  }

  void renameLayer(String layerId, String nextName) {
    final trimmed = nextName.trim();
    if (trimmed.isEmpty) return;
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0 || _layers[idx].name == trimmed) return;
    _pushUndo();
    final next = List<StudioLayer>.from(_layers);
    next[idx] = next[idx].copyWith(name: trimmed);
    _layers = next;
    _safeNotify();
  }

  void setLayerColorTag(String layerId, int argb) {
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0) return;
    _pushUndo();
    final next = List<StudioLayer>.from(_layers);
    next[idx] = next[idx].copyWith(colorTagArgb: argb);
    _layers = next;
    _safeNotify();
  }

  /// Reparents [layerId] under [newParentId], rejecting self/descendant cycles.
  bool reparentLayer(String layerId, String? newParentId) {
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0) return false;
    if (newParentId != null && _isLayerInSubtree(newParentId, layerId)) {
      return false;
    }
    if (_layers[idx].parentLayerId == newParentId) return false;
    _pushUndo();
    final next = List<StudioLayer>.from(_layers);
    next[idx] = next[idx].copyWith(parentLayerId: newParentId);
    _layers = next;
    _safeNotify();
    return true;
  }

  void assignItemsToLayer(Set<String> itemIds, String? layerId) {
    if (itemIds.isEmpty) return;
    _pushUndo();
    _items = _items
        .map(
          (i) => itemIds.contains(i.id) ? i.copyWith(layerId: layerId) : i,
        )
        .toList();
    _safeNotify();
  }

  void toggleLayerVisibility(String layerId) {
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0) return;
    _pushUndo();
    final next = List<StudioLayer>.from(_layers);
    next[idx] = next[idx].copyWith(visible: !next[idx].visible);
    _layers = next;
    _safeNotify();
  }

  void toggleLayerLock(String layerId) {
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0) return;
    _pushUndo();
    final next = List<StudioLayer>.from(_layers);
    next[idx] = next[idx].copyWith(locked: !next[idx].locked);
    _layers = next;
    _safeNotify();
  }

  void toggleLayerExpanded(String layerId) {
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0) return;
    final next = List<StudioLayer>.from(_layers);
    next[idx] = next[idx].copyWith(expanded: !next[idx].expanded);
    _layers = next;
    _safeNotify();
  }

  void deleteLayer(String layerId) {
    final idx = _layers.indexWhere((l) => l.id == layerId);
    if (idx < 0) return;
    _pushUndo();
    final fallbackParent = _layers[idx].parentLayerId;
    _layers = _layers
        .where((l) => l.id != layerId)
        .map(
          (l) => l.parentLayerId == layerId
              ? l.copyWith(parentLayerId: fallbackParent)
              : l,
        )
        .toList();
    _items = _items
        .map(
          (i) => i.layerId == layerId
              ? i.copyWith(layerId: fallbackParent)
              : i,
        )
        .toList();
    if (_isolatedLayerId == layerId) _isolatedLayerId = null;
    _safeNotify();
  }

  void enterIsolationMode({String? groupId, String? layerId}) {
    if (groupId == null && layerId == null) return;
    _isolatedGroupId = groupId;
    _isolatedLayerId = groupId == null ? layerId : null;
    _selectedObjectIds = _items
        .where((i) => !i.excluded && isItemInIsolation(i))
        .map((i) => i.id)
        .toSet();
    _safeNotify();
  }

  void exitIsolationMode() {
    if (!isInIsolationMode) return;
    _isolatedGroupId = null;
    _isolatedLayerId = null;
    _safeNotify();
  }

  StudioArtboard addArtboard({
    String? name,
    double? widthMm,
    double? heightMm,
  }) {
    _pushUndo();
    final list = List<StudioArtboard>.from(_artboards);
    if (list.isEmpty) {
      final first = StudioArtboard(
        id: 'ab_${++_artboardCounter}',
        name: 'Artboard 1',
        xMm: 0.0,
        yMm: 0.0,
        widthMm: _machinePreset.hoopWidthMm,
        heightMm: _machinePreset.hoopHeightMm,
      );
      list.add(first);
      _activeArtboardId ??= first.id;
    }
    final w = (widthMm ?? _machinePreset.hoopWidthMm).clamp(20.0, 500.0);
    final h = (heightMm ?? _machinePreset.hoopHeightMm).clamp(20.0, 500.0);
    final maxRight = list.fold<double>(
      double.negativeInfinity,
      (acc, ab) => math.max(acc, ab.maxX),
    );
    final created = StudioArtboard(
      id: 'ab_${++_artboardCounter}',
      name: (name != null && name.trim().isNotEmpty)
          ? name.trim()
          : 'Artboard ${list.length + 1}',
      xMm: maxRight + 15.0 + w * 0.5,
      yMm: 0.0,
      widthMm: w,
      heightMm: h,
    );
    list.add(created);
    _artboards = list;
    _activeArtboardId = created.id;
    _safeNotify();
    return created;
  }

  void renameArtboard(String artboardId, String nextName) {
    final trimmed = nextName.trim();
    if (trimmed.isEmpty) return;
    final idx = _artboards.indexWhere((a) => a.id == artboardId);
    if (idx < 0 || _artboards[idx].name == trimmed) return;
    _pushUndo();
    final next = List<StudioArtboard>.from(_artboards);
    next[idx] = next[idx].copyWith(name: trimmed);
    _artboards = next;
    _safeNotify();
  }

  void resizeArtboard(
    String artboardId, {
    double? widthMm,
    double? heightMm,
    double? xMm,
    double? yMm,
  }) {
    final idx = _artboards.indexWhere((a) => a.id == artboardId);
    if (idx < 0) return;
    _pushUndo();
    final next = List<StudioArtboard>.from(_artboards);
    next[idx] = next[idx].copyWith(
      widthMm: widthMm,
      heightMm: heightMm,
      xMm: xMm,
      yMm: yMm,
    );
    _artboards = next;
    _safeNotify();
  }

  void deleteArtboard(String artboardId) {
    if (_artboards.length <= 1) return;
    final next = _artboards.where((a) => a.id != artboardId).toList();
    if (next.length == _artboards.length) return;
    _pushUndo();
    _artboards = next;
    if (_activeArtboardId == artboardId) {
      _activeArtboardId = next.first.id;
    }
    _safeNotify();
  }

  void selectArtboard(String artboardId) {
    if (_activeArtboardId == artboardId) return;
    if (!_artboards.any((a) => a.id == artboardId)) return;
    _activeArtboardId = artboardId;
    _safeNotify();
  }

  String exportArtboardSvgText(String artboardId) {
    StudioArtboard? ab;
    for (final a in _artboards) {
      if (a.id == artboardId) {
        ab = a;
        break;
      }
    }
    final objs = visibleTransformedObjects;
    if (ab == null) {
      return exportAppearanceAwareSvg(
        items: _items,
        transformedObjects: objs,
        label: _designLabel,
      );
    }
    return exportAppearanceAwareSvg(
      items: _items,
      transformedObjects: objs,
      label: '${_designLabel}_${ab.name}',
      viewMinX: ab.minX + _baseCenterX - _offsetXMm,
      viewMinY: ab.minY + _baseCenterY - _offsetYMm,
      viewWidthMm: ab.widthMm,
      viewHeightMm: ab.heightMm,
    );
  }

  /// Moves and/or resizes the unlocked selection numerically in millimeter space.
  Future<void> setSelectedObjectBounds({
    double? xMm,
    double? yMm,
    double? widthMm,
    double? heightMm,
    bool keepAspect = false,
  }) async {
    final targetIds = selectedItems
        .where((i) => !i.locked)
        .map((i) => i.id)
        .toSet();
    if (targetIds.isEmpty) return;

    final selectedObjs = _items
        .where((i) => targetIds.contains(i.id))
        .map((i) => i.baseObject)
        .toList(growable: false);
    final b = computeObjectsBounds(selectedObjs);
    final curW = math.max(0.1, b.maxX - b.minX);
    final curH = math.max(0.1, b.maxY - b.minY);
    final curCx = (b.minX + b.maxX) * 0.5;
    final curCy = (b.minY + b.maxY) * 0.5;

    var sx = widthMm != null ? (widthMm.clamp(0.5, 400.0) / curW) : 1.0;
    var sy = heightMm != null ? (heightMm.clamp(0.5, 400.0) / curH) : 1.0;
    if (keepAspect) {
      if (widthMm != null && heightMm == null) {
        sy = sx;
      } else if (heightMm != null && widthMm == null) {
        sx = sy;
      }
    }

    final nextCx = xMm ?? curCx;
    final nextCy = yMm ?? curCy;
    final dx = nextCx - curCx;
    final dy = nextCy - curCy;

    _pushUndo();
    _items = _items.map((item) {
      if (!targetIds.contains(item.id)) return item;
      var obj = item.baseObject;
      if ((sx - 1.0).abs() > 1e-5 || (sy - 1.0).abs() > 1e-5) {
        obj = scaleStudioObject(
          obj,
          pivotX: curCx,
          pivotY: curCy,
          scaleX: sx,
          scaleY: sy,
        );
      }
      if (dx.abs() > 1e-5 || dy.abs() > 1e-5) {
        obj = translateStudioObject(obj, dx, dy);
      }
      final nextBp = item.bezierPath?.copyWith(
        anchors: item.bezierPath!.anchors
            .map(
              (a) => a.copyWith(
                position: Point2D(
                  x: curCx + (a.position.x - curCx) * sx + dx,
                  y: curCy + (a.position.y - curCy) * sy + dy,
                ),
                inHandle: a.inHandle == null
                    ? null
                    : Point2D(
                        x: curCx + (a.inHandle!.x - curCx) * sx + dx,
                        y: curCy + (a.inHandle!.y - curCy) * sy + dy,
                      ),
                outHandle: a.outHandle == null
                    ? null
                    : Point2D(
                        x: curCx + (a.outHandle!.x - curCx) * sx + dx,
                        y: curCy + (a.outHandle!.y - curCy) * sy + dy,
                      ),
              ),
            )
            .toList(growable: false),
      );
      final nextRect = item.rectMeta?.copyWith(
        x: curCx + (item.rectMeta!.x - curCx) * sx + dx,
        y: curCy + (item.rectMeta!.y - curCy) * sy + dy,
        widthMm: (item.rectMeta!.widthMm * sx).clamp(0.5, 400.0),
        heightMm: (item.rectMeta!.heightMm * sy).clamp(0.5, 400.0),
      );
      return item.copyWith(
        baseObject: obj,
        bezierPath: nextBp,
        rectMeta: nextRect,
        textMeta: item.textMeta?.translate(dx, dy),
      );
    }).toList();
    _rebuildTransformedObjects();
    _safeNotify();
    await regenerateStitches(immediate: true);
  }

  RulerGuide addRulerGuide({
    required bool isHorizontal,
    required double coordHoopMm,
  }) {
    _pushUndo();
    final guide = RulerGuide(
      id: 'guide_${++_guideCounter}',
      isHorizontal: isHorizontal,
      coordHoopMm: coordHoopMm,
    );
    _guides = [..._guides, guide];
    _safeNotify();
    return guide;
  }

  void moveRulerGuide(String guideId, double coordHoopMm, {bool recordUndo = false}) {
    if (_guidesLocked) return;
    final idx = _guides.indexWhere((g) => g.id == guideId);
    if (idx < 0) return;
    if (recordUndo) _pushUndo();
    final next = List<RulerGuide>.from(_guides);
    next[idx] = next[idx].copyWith(coordHoopMm: coordHoopMm);
    _guides = next;
    _safeNotify();
  }

  void removeRulerGuide(String guideId) {
    if (_guidesLocked) return;
    final next = _guides.where((g) => g.id != guideId).toList();
    if (next.length == _guides.length) return;
    _pushUndo();
    _guides = next;
    _safeNotify();
  }

  void clearRulerGuides() {
    if (_guides.isEmpty) return;
    _pushUndo();
    _guides = const [];
    _safeNotify();
  }

  void toggleGuidesLocked() {
    _guidesLocked = !_guidesLocked;
    _safeNotify();
  }

  void toggleSnapToSegments() {
    _snapToSegments = !_snapToSegments;
    _safeNotify();
  }

  void toggleWireframeMode() {
    _wireframeMode = !_wireframeMode;
    _safeNotify();
  }

  void toggleNavigatorMinimap() {
    _showNavigatorMinimap = !_showNavigatorMinimap;
    _safeNotify();
  }

  void setNavigatorMinimap(bool visible) {
    if (_showNavigatorMinimap == visible) return;
    _showNavigatorMinimap = visible;
    _safeNotify();
  }

  Future<Uint8List> exportSvgBytes() async {
    final svg = await exportSvgText();
    return Uint8List.fromList(utf8.encode(svg));
  }

  Future<Uint8List> exportBytes(EmbroideryExportFormat format) {
    return switch (format) {
      EmbroideryExportFormat.pes => exportPesBytes(),
      EmbroideryExportFormat.dst => exportDstBytes(),
      EmbroideryExportFormat.jef => exportJefBytes(),
      EmbroideryExportFormat.exp => exportExpBytes(),
      EmbroideryExportFormat.vp3 => exportVp3Bytes(),
      EmbroideryExportFormat.xxx => exportXxxBytes(),
      EmbroideryExportFormat.hus => exportHusBytes(),
      EmbroideryExportFormat.svg => exportSvgBytes(),
    };
  }

  /// Generates a standalone printable HTML Production Worksheet (ready for
  /// Print / Save as PDF) with inline SVG preview, hoop/stitch stats, run time
  /// estimate, and ordered thread sequence table.
  Future<String> exportProductionWorksheetHtml({
    required AppStrings strings,
    int stitchesPerMinute = 650,
    DateTime? now,
  }) async {
    if (!canExportStitches && !canExportSvg) {
      throw StateError('No stitches or vector shapes available for worksheet.');
    }
    final previewSvg = visibleTransformedObjects.isNotEmpty
        ? await exportSvgText()
        : '';
    final plan = _stitchPlan;
    final itemsById = <String, StudioItem>{
      for (final i in _items) i.id: i,
    };

    String hexOf(int r, int g, int b) {
      String h(int v) =>
          (v & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
      return '#${h(r)}${h(g)}${h(b)}';
    }

    String brandDisplay(ThreadBrand brand) => brand.displayName;

    final stops = <WorksheetColorStop>[];
    if (plan != null && plan.blocks.isNotEmpty) {
      for (var i = 0; i < plan.blocks.length; i++) {
        final b = plan.blocks[i];
        StudioItem? matched;
        for (final oid in b.objectIds) {
          final found = itemsById[oid];
          if (found != null) {
            matched = found;
            break;
          }
        }
        final brandLabel = matched != null
            ? brandDisplay(matched.threadBrand)
            : 'Brother';
        final code = matched != null
            ? matched.effectiveThreadCode
            : '${b.brotherIndex}';
        final name = matched != null
            ? matched.effectiveThreadName
            : b.brotherName;
        stops.add(
          WorksheetColorStop(
            stopNumber: i + 1,
            brandLabel: brandLabel,
            threadCode: code,
            threadName: name,
            hexColor: hexOf(b.colorR, b.colorG, b.colorB),
            stitchCount: b.stitchCount,
            jumpCount: b.jumpCount,
            trimCount: b.trimCount,
          ),
        );
      }
    }

    final fileName = _sourceFileName?.trim().isNotEmpty == true
        ? _sourceFileName!.trim()
        : '${_designLabel.toLowerCase()}.ostitch';
    final timestamp = (now ?? DateTime.now()).toIso8601String();

    return buildProductionWorksheetHtml(
      ProductionWorksheetData(
        designLabel: _designLabel,
        fileName: fileName,
        hoopName: strings.machinePresetDisplayName(_machinePreset),
        hoopWidthMm: _machinePreset.hoopWidthMm,
        hoopHeightMm: _machinePreset.hoopHeightMm,
        designWidthMm: effectiveWidthMm,
        designHeightMm: effectiveHeightMm,
        exceedsHoop: exceedsHoop,
        totalStitches: plan?.totalStitches ?? 0,
        totalJumps: plan?.totalJumps ?? 0,
        totalTrims: plan?.totalTrims ?? 0,
        stitchesPerMinute: stitchesPerMinute,
        colorStops: stops,
        previewSvg: previewSvg,
        generatedAtIso: timestamp,
        strings: strings,
      ),
    );
  }

  /// Builds a versioned `.ostitch` snapshot of the current studio project.
  StudioProjectDocument toProjectDocument() {
    return StudioProjectDocument(
      version: ostitchSchemaVersion,
      designLabel: _designLabel,
      machinePresetId: _machinePreset.id,
      customHoopWidthMm:
          _machinePreset.isCustom ? _machinePreset.hoopWidthMm : null,
      customHoopHeightMm:
          _machinePreset.isCustom ? _machinePreset.hoopHeightMm : null,
      baseWidthMm: _baseWidthMm,
      baseHeightMm: _baseHeightMm,
      baseCenterX: _baseCenterX,
      baseCenterY: _baseCenterY,
      targetWidthMm: _targetWidthMm,
      targetHeightMm: _targetHeightMm,
      lockAspectRatio: _lockAspectRatio,
      offsetXMm: _offsetXMm,
      offsetYMm: _offsetYMm,
      rotationDeg: _rotationDeg,
      items: List<StudioItem>.from(_items),
      activeThreadBrand: _activeThreadBrand,
      activeFabricPresetId: _activeFabricPresetId,
      colorways: List<StudioColorway>.from(_colorways),
      activeColorwayId: _activeColorwayId,
      documentSwatches: List<DocumentSwatch>.from(_documentSwatches),
      layers: List<StudioLayer>.from(_layers),
      artboards: List<StudioArtboard>.from(_artboards),
      activeArtboardId: _activeArtboardId,
      guides: List<RulerGuide>.from(_guides),
    );
  }

  /// Serializes the current studio project to formatted `.ostitch` JSON.
  String serializeProjectJson() => toProjectDocument().toJsonString();

  /// Loads a `.ostitch` JSON document into the studio, resets the undo/redo
  /// history cleanly, and immediately regenerates stitches via the engine.
  Future<StudioProjectDocument> loadProjectJson(
    String jsonText, {
    String? fileName,
    String? filePath,
    String? projectId,
  }) async {
    final doc = StudioProjectDocument.fromJsonString(jsonText);

    final normalizedPath =
        (filePath != null && filePath.trim().isNotEmpty)
            ? normalizeProjectPath(filePath)
            : null;

    _debounceTimer?.cancel();
    _genNonce++;
    _lastError = null;
    _sourceImageBytes = null;
    _sourceSvgText = null;
    _sourceFileName = fileName;
    _projectFilePath = normalizedPath;
    _projectId = projectId ??
        (normalizedPath != null
            ? canonicalProjectPathKey(normalizedPath)
            : 'proj_${++_projectIdSeq}');
    _isSvgSource = false;
    _sourceWidthPx = 0;
    _sourceHeightPx = 0;

    _machinePreset = MachinePresets.resolve(
      doc.machinePresetId,
      customWidthMm: doc.customHoopWidthMm,
      customHeightMm: doc.customHoopHeightMm,
    );
    _designLabel = doc.designLabel;
    _items = List<StudioItem>.from(doc.items);
    _baseWidthMm = doc.baseWidthMm;
    _baseHeightMm = doc.baseHeightMm;
    _baseCenterX = doc.baseCenterX;
    _baseCenterY = doc.baseCenterY;
    _targetWidthMm = doc.targetWidthMm;
    _targetHeightMm = doc.targetHeightMm;
    _lockAspectRatio = doc.lockAspectRatio;
    _rotationDeg = doc.rotationDeg;
    _offsetXMm = doc.offsetXMm;
    _offsetYMm = doc.offsetYMm;
    _activeThreadBrand = doc.activeThreadBrand;
    _activeFabricPresetId = doc.activeFabricPresetId;
    _colorways = List<StudioColorway>.from(doc.colorways);
    _activeColorwayId = doc.activeColorwayId;
    _documentSwatches = List<DocumentSwatch>.from(doc.documentSwatches);
    var maxSwId = _swatchCounter;
    final swPattern = RegExp(r'^sw_(\d+)$');
    for (final sw in _documentSwatches) {
      final m = swPattern.firstMatch(sw.id);
      if (m != null) {
        final parsed = int.tryParse(m.group(1)!) ?? 0;
        if (parsed > maxSwId) maxSwId = parsed;
      }
    }
    _swatchCounter = maxSwId;
    _layers = List<StudioLayer>.from(doc.layers);
    _artboards = List<StudioArtboard>.from(doc.artboards);
    _activeArtboardId = doc.activeArtboardId;
    _guides = List<RulerGuide>.from(doc.guides);
    _isolatedGroupId = null;
    _isolatedLayerId = null;
    var maxCwId = _colorwayCounter;
    final cwPattern = RegExp(r'^cw_(\d+)$');
    for (final cw in _colorways) {
      final m = cwPattern.firstMatch(cw.id);
      if (m != null) {
        final parsed = int.tryParse(m.group(1)!) ?? 0;
        if (parsed > maxCwId) maxCwId = parsed;
      }
    }
    _colorwayCounter = maxCwId;
    _traceConfig = copyTraceConfig(_traceConfig, targetWidthMm: _targetWidthMm);

    // Advance manual and group ID counters past any loaded `manual_<N>` / `G<N>`.
    var maxManualId = _manualIdCounter;
    var maxGroupId = _groupCounter;
    final manualPattern = RegExp(r'^manual_(\d+)$');
    final groupPattern = RegExp(r'^G(\d+)$');
    for (final item in _items) {
      final m = manualPattern.firstMatch(item.id);
      if (m != null) {
        final parsed = int.tryParse(m.group(1)!) ?? 0;
        if (parsed > maxManualId) maxManualId = parsed;
      }
      final g = item.groupId == null ? null : groupPattern.firstMatch(item.groupId!);
      if (g != null) {
        final parsed = int.tryParse(g.group(1)!) ?? 0;
        if (parsed > maxGroupId) maxGroupId = parsed;
      }
    }
    _manualIdCounter = maxManualId;
    _groupCounter = maxGroupId;

    _selectedObjectIds = const {};
    _selectedNodeHandle = null;
    _draftPoints = const [];
    _bezierDraftAnchors = const [];
    _isDraggingNode = false;
    _isDraggingOffset = false;
    _isTranslatingObjects = false;
    _translateDragOriginCenterHoopMm = null;
    _simulatorTimeline = SimulatorTimeline.empty;
    simulatorStitchNotifier.value = 0;
    _simulatorPlaying = false;
    _undoStack.clear();
    _redoStack.clear();
    _currentRevision = 0;
    _savedRevision = 0;

    _rebuildTransformedObjects();
    await _runGenerateStitchesNow();
    return doc;
  }

  /// Saves the current project as a `.ostitch` JSON file via `file_picker`.
  Future<Uri?> saveProject({String? dialogTitle}) async {
    final jsonText = serializeProjectJson();
    final bytes = Uint8List.fromList(utf8.encode(jsonText));
    final fileName = '${_designLabel.toLowerCase()}.ostitch';
    final saved = await FilePicker.saveFile(
      dialogTitle: dialogTitle ?? 'Save Project (.ostitch)',
      fileName: fileName,
      bytes: bytes,
    );
    if (saved != null) {
      final normalized = normalizeProjectPath(saved.toString());
      markSaved(fileName: fileName, filePath: normalized);
    }
    return saved;
  }

  /// Opens a `.ostitch` JSON project file via `file_picker` and regenerates
  /// stitches immediately. Returns `null` if the user cancelled the picker.
  Future<StudioProjectDocument?> openProject({String? dialogTitle}) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['ostitch'],
      dialogTitle: dialogTitle ?? 'Open Project (.ostitch)',
    );
    if (files.isEmpty) return null;
    final file = files.first;
    final bytes = await file.readAsBytes();
    final jsonText = utf8.decode(bytes);
    return loadProjectJson(jsonText, fileName: file.name, filePath: file.path);
  }

  void resetDocument() {
    _debounceTimer?.cancel();
    _genNonce++;
    _projectId = 'proj_${++_projectIdSeq}';
    _sourceImageBytes = null;
    _sourceSvgText = null;
    _sourceFileName = null;
    _projectFilePath = null;
    _isSvgSource = false;
    _sourceWidthPx = 0;
    _sourceHeightPx = 0;
    _items = const [];
    _transformedActiveObjects = const [];
    _activeBounds = const Bounds2D(minX: 0, minY: 0, maxX: 0, maxY: 0);
    _stitchPlan = null;
    _objectStitchCounts = const {};
    _designLabel = 'OPEN_STITCH';
    _baseWidthMm = 0.0;
    _baseHeightMm = 0.0;
    _targetWidthMm = _machinePreset.safeDefaultTargetWidthMm;
    _targetHeightMm = _targetWidthMm;
    _rotationDeg = 0.0;
    _offsetXMm = 0.0;
    _offsetYMm = 0.0;
    _activeThreadBrand = ThreadBrand.brother;
    _activeFabricPresetId = null;
    _colorways = const [];
    _activeColorwayId = null;
    _documentSwatches = const [];
    _layers = const [];
    _artboards = const [];
    _activeArtboardId = null;
    _guides = const [];
    _isolatedGroupId = null;
    _isolatedLayerId = null;
    _angleUndoPushed = false;
    _selectedObjectIds = const {};
    _selectedNodeHandle = null;
    _draftPoints = const [];
    _bezierDraftAnchors = const [];
    _groupCounter = 0;
    _isDraggingNode = false;
    _isTranslatingObjects = false;
    _translateDragOriginCenterHoopMm = null;
    _simulatorTimeline = SimulatorTimeline.empty;
    simulatorStitchNotifier.value = 0;
    _simulatorPlaying = false;
    _undoStack.clear();
    _redoStack.clear();
    _currentRevision = 0;
    _savedRevision = 0;
    _isBusy = false;
    _lastError = null;
    _safeNotify();
  }
}
