import 'package:flutter/foundation.dart';

import '../l10n/app_strings.dart';
import '../models/machine_preset.dart';
import '../ui/studio_canvas.dart';
import 'studio_controller.dart';
import 'studio_engine.dart';

/// Represents one open project tab inside Open Stitch Studio, owning its
/// independent [StudioController] (unless injected externally for tests) and
/// viewport [StudioCanvasController].
class ProjectTab {
  ProjectTab({
    required this.id,
    required this.controller,
    required this.canvasController,
    required this.ownsController,
    required this.untitledNumber,
  });

  final String id;
  final StudioController controller;
  final StudioCanvasController canvasController;
  final bool ownsController;
  final int untitledNumber;

  bool get isDirty => controller.isDirty;

  String displayTitle(AppStrings s) {
    final fileName = controller.sourceFileName;
    if (fileName != null && fileName.trim().isNotEmpty) {
      return fileName.trim();
    }
    if (controller.allItems.isNotEmpty) {
      return controller.designLabel;
    }
    return s.untitledProjectTab(untitledNumber);
  }

  void dispose() {
    canvasController.dispose();
    if (ownsController) {
      controller.dispose();
    }
  }
}

/// Manages multiple open [ProjectTab] instances, forwarding active and tab-level
/// change notifications to the Studio UI.
class ProjectTabManager extends ChangeNotifier {
  ProjectTabManager({
    this._engine,
    StudioController? initialController,
    this._initialMachinePreset = MachinePresets.defaultPreset,
  }) {
    final firstController = initialController ??
        StudioController(
          engine: _engine,
          initialMachinePreset: _initialMachinePreset,
        );
    final first = ProjectTab(
      id: 'tab_${++_nextTabId}',
      controller: firstController,
      canvasController: StudioCanvasController(),
      ownsController: initialController == null,
      untitledNumber: ++_nextUntitledNumber,
    );
    _tabs.add(first);
    first.controller.addListener(_onTabChanged);
  }

  final StudioEngine? _engine;
  final MachinePreset _initialMachinePreset;

  final List<ProjectTab> _tabs = [];
  int _activeIndex = 0;
  int _nextTabId = 0;
  int _nextUntitledNumber = 0;
  bool _disposed = false;

  // Cached settings applied to newly created tabs.
  MachinePreset? _syncedPreset;
  bool _syncedSnapToGrid = false;
  bool _syncedSnapToPoints = false;
  double _syncedGridSpacingMm = 5.0;

  List<ProjectTab> get tabs => List.unmodifiable(_tabs);
  int get activeIndex => _activeIndex.clamp(0, _tabs.length - 1);
  ProjectTab get activeTab => _tabs[activeIndex];
  bool get hasAnyDirtyTab => _tabs.any((t) => t.isDirty);
  List<ProjectTab> get dirtyTabs =>
      _tabs.where((t) => t.isDirty).toList(growable: false);

  void _onTabChanged() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void syncSettings({
    required MachinePreset preset,
    required bool snapToGrid,
    required bool snapToPoints,
    required double gridSpacingMm,
  }) {
    _syncedPreset = preset;
    _syncedSnapToGrid = snapToGrid;
    _syncedSnapToPoints = snapToPoints;
    _syncedGridSpacingMm = gridSpacingMm;
    for (final tab in _tabs) {
      tab.controller.updateMachinePreset(preset);
      tab.controller.setSnapToGrid(snapToGrid);
      tab.controller.setSnapToPoints(snapToPoints);
      tab.controller.setGridSpacingMm(gridSpacingMm);
    }
  }

  ProjectTab createNewTab({bool switchTo = true}) {
    final ctrl = StudioController(
      engine: _engine,
      initialMachinePreset: _syncedPreset ?? _initialMachinePreset,
    );
    ctrl.setSnapToGrid(_syncedSnapToGrid);
    ctrl.setSnapToPoints(_syncedSnapToPoints);
    ctrl.setGridSpacingMm(_syncedGridSpacingMm);

    final tab = ProjectTab(
      id: 'tab_${++_nextTabId}',
      controller: ctrl,
      canvasController: StudioCanvasController(),
      ownsController: true,
      untitledNumber: ++_nextUntitledNumber,
    );
    _tabs.add(tab);
    ctrl.addListener(_onTabChanged);
    if (switchTo) {
      _activeIndex = _tabs.length - 1;
    }
    notifyListeners();
    return tab;
  }

  void selectTab(int index) {
    if (index < 0 || index >= _tabs.length || index == _activeIndex) return;
    _activeIndex = index;
    notifyListeners();
  }

  void closeTabAt(int index) {
    if (index < 0 || index >= _tabs.length) return;
    if (_tabs.length == 1) {
      // Never leave zero tabs: reset the last tab cleanly to a blank state.
      final only = _tabs.first;
      only.controller.resetDocument();
      only.canvasController.fitHoop();
      notifyListeners();
      return;
    }

    final removed = _tabs.removeAt(index);
    removed.controller.removeListener(_onTabChanged);
    removed.dispose();

    if (_activeIndex >= _tabs.length) {
      _activeIndex = _tabs.length - 1;
    } else if (index < _activeIndex) {
      _activeIndex -= 1;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final tab in _tabs) {
      tab.controller.removeListener(_onTabChanged);
      tab.dispose();
    }
    _tabs.clear();
    super.dispose();
  }
}
