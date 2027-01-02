import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/machine_preset.dart';
import '../src/rust/geom/boolean.dart';
import '../studio/autosave_recovery.dart';
import '../studio/project_tab_manager.dart';
import '../studio/recent_projects.dart';
import '../studio/shortcut_registry.dart';
import '../studio/startup_file_loader.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_engine.dart';
import '../studio/studio_models.dart';
import '../studio/workspace_layout.dart';
import 'app_settings.dart';
import 'desktop_menu_bar.dart';
import 'inspector_panel.dart';
import 'project_tab_bar.dart';
import 'sequence_panel.dart';
import 'settings_screen.dart';
import 'simulator_bar.dart';
import 'status_bar.dart';
import 'studio_canvas.dart';
import 'tool_rail.dart';
import 'top_menu_bar.dart';

enum _UnsavedChoice { save, dontSave, cancel }

/// Persistent docked Wilcom/Inkscape-style Flutter Studio workspace wired
/// directly to `open_stitch_core` via [StudioEngine].
class StudioScreen extends StatefulWidget {
  const StudioScreen({
    super.key,
    this.engine,
    this.controller,
    this.initialProjectPath,
    this.startupFileReader,
    this.onExit,
    this.recoveryStore,
    this.autoSaveIntervalOverride,
  });

  /// Optional engine override for tests (defaults to [RustStudioEngine]).
  final StudioEngine? engine;

  /// Optional externally owned controller (primarily for testing).
  final StudioController? controller;

  /// Optional `.ostitch` path supplied via CLI argument on launch.
  final String? initialProjectPath;

  /// Optional reader override for tests loading startup `.ostitch` files.
  final Future<String> Function(String path)? startupFileReader;

  /// Optional exit callback (defaults to [SystemNavigator.pop]).
  final VoidCallback? onExit;

  /// Optional recovery store override for testing auto-save & crash recovery.
  final RecoveryStore? recoveryStore;

  /// Optional auto-save timer interval override for testing.
  final Duration? autoSaveIntervalOverride;

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  late final ProjectTabManager _tabManager;
  late final RecoveryStore _recoveryStore;
  AppLifecycleListener? _lifecycleListener;
  final FocusNode _shortcutFocusNode =
      FocusNode(debugLabel: 'StudioKeyboardShortcuts');

  Timer? _autoSaveTimer;
  Duration? _activeAutoSaveInterval;
  bool _autoSaveWasEnabled = true;
  bool _autoSaveInFlight = false;
  bool _recoveryPromptShown = false;
  String? _lastWindowTitle;
  AppSettingsController? _boundSettings;
  final Map<String, int> _lastAutoSavedRevisionByTabId = {};

  double _sequenceFraction = 0.42;
  bool _showSequencePanel = true;
  bool _showPropertiesPanel = true;
  bool _floatingSequence = false;
  bool _floatingProperties = false;
  Offset _floatingSeqOffset = const Offset(72, 16);
  Offset _floatingPropsOffset = const Offset(72, 240);
  String? _lastShownError;

  StudioController get _controller => _tabManager.activeTab.controller;
  StudioCanvasController get _canvasController =>
      _tabManager.activeTab.canvasController;

  @override
  void initState() {
    super.initState();
    _recoveryStore = widget.recoveryStore ?? createDefaultRecoveryStore();
    _tabManager = ProjectTabManager(
      engine: widget.engine,
      initialController: widget.controller,
    );
    _tabManager.addListener(_onTabManagerChanged);
    _lifecycleListener = AppLifecycleListener(
      onExitRequested: _handleAppExitRequested,
      onStateChange: _handleAppLifecycleState,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final startupPath = widget.initialProjectPath;
      if (startupPath != null) {
        await _loadStartupProject(startupPath);
      }
      if (mounted) {
        await _checkPendingRecovery();
      }
    });
  }

  Future<void> _loadStartupProject(String rawPath) async {
    final cleanPath = extractStartupProjectPath([rawPath]);
    if (cleanPath == null || !mounted) return;
    final basename = startupFileBasename(cleanPath);
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;

    try {
      await _controller.engine.initialize();
      final reader = widget.startupFileReader ?? readStartupProjectFileText;
      final jsonText = await reader(cleanPath);
      if (!mounted) return;
      final doc = await _controller.loadProjectJson(
        jsonText,
        fileName: basename,
        filePath: cleanPath,
      );
      if (!mounted) return;
      if ((doc.machinePresetId == MachinePresets.customId ||
              !settings.availableMachinePresets
                  .any((p) => p.id == doc.machinePresetId)) &&
          doc.customHoopWidthMm != null &&
          doc.customHoopHeightMm != null) {
        await settings.setCustomHoopSize(
          widthMm: doc.customHoopWidthMm,
          heightMm: doc.customHoopHeightMm,
        );
      } else {
        await settings.setMachinePresetId(doc.machinePresetId);
      }
      await settings.recordRecentProject(
        RecentProjectEntry(
          projectKey: _controller.projectId,
          title: basename,
          fileName: basename,
          filePath: _controller.projectFilePath,
          updatedAtIso: DateTime.now().toUtc().toIso8601String(),
          isAutoSave: false,
        ),
      );
      _showSnack(s.openedProjectMessage(basename));
    } on StartupFileNotFoundException {
      if (!mounted) return;
      _showSnack(s.startupFileNotFound(basename), isError: true);
    } on UnsupportedProjectVersionException catch (e) {
      if (!mounted) return;
      _showSnack(
        s.startupProjectUnsupportedVersion(
          e.foundVersion,
          e.maxSupportedVersion,
        ),
        isError: true,
      );
    } on FormatException {
      if (!mounted) return;
      _showSnack(s.startupProjectCorrupt(basename), isError: true);
    } catch (e) {
      if (!mounted) return;
      _showSnack(s.projectOpenFailed(e), isError: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = AppSettingsScope.of(context);
    if (!identical(_boundSettings, settings)) {
      _boundSettings?.removeListener(_onSettingsChanged);
      _boundSettings = settings;
      _boundSettings!.addListener(_onSettingsChanged);
    }
    _tabManager.syncSettings(
      preset: settings.machinePreset,
      snapToGrid: settings.snapToGrid,
      snapToPoints: settings.snapToPoints,
      gridSpacingMm: settings.gridSpacingMm,
    );
    _recoveryStore.setCustomDirectoryPath(settings.customAutoSaveDir);
    _reconfigureAutoSaveTimer(settings);
    _syncWindowTitle();
  }

  void _onSettingsChanged() {
    final settings = _boundSettings;
    if (settings == null || !mounted) return;
    _tabManager.syncSettings(
      preset: settings.machinePreset,
      snapToGrid: settings.snapToGrid,
      snapToPoints: settings.snapToPoints,
      gridSpacingMm: settings.gridSpacingMm,
    );
    _recoveryStore.setCustomDirectoryPath(settings.customAutoSaveDir);
    _reconfigureAutoSaveTimer(settings);
    _syncWindowTitle();
  }

  void _reconfigureAutoSaveTimer(AppSettingsController settings) {
    final enabled = settings.autoSaveEnabled;
    final interval = widget.autoSaveIntervalOverride ??
        Duration(minutes: settings.autoSaveIntervalMin);
    if (enabled == _autoSaveWasEnabled &&
        interval == _activeAutoSaveInterval &&
        (enabled ? _autoSaveTimer != null : _autoSaveTimer == null)) {
      return;
    }
    _autoSaveTimer?.cancel();
    _autoSaveTimer = null;
    _autoSaveWasEnabled = enabled;
    _activeAutoSaveInterval = interval;
    if (enabled) {
      _autoSaveTimer = Timer.periodic(interval, (_) {
        _performAutoSave();
      });
    }
  }

  void _handleAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      final settings = _boundSettings;
      if (settings != null && settings.autoSaveEnabled) {
        _performAutoSave();
      }
    }
  }

  Future<void> _performAutoSave() async {
    if (_autoSaveInFlight || !mounted) return;
    final settings = _boundSettings;
    if (settings == null || !settings.autoSaveEnabled) return;
    _autoSaveInFlight = true;
    try {
      final s = settings.strings;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      final snapshots = <RecoveryTabSnapshot>[];
      final changedTabs = <(ProjectTab tab, RecoveryTabSnapshot snap)>[];
      for (final tab in _tabManager.tabs) {
        if (tab.isDirty && tab.controller.allItems.isNotEmpty) {
          final snap = RecoveryTabSnapshot(
            projectKey: tab.controller.projectId,
            title: tab.displayTitle(s),
            fileName: tab.controller.sourceFileName,
            projectFilePath: tab.controller.projectFilePath,
            projectJson: tab.controller.serializeProjectJson(),
          );
          snapshots.add(snap);
          if (_lastAutoSavedRevisionByTabId[tab.id] !=
              tab.controller.changeRevision) {
            changedTabs.add((tab, snap));
          }
        }
      }
      if (snapshots.isEmpty) {
        await _recoveryStore.clear();
      } else {
        await _recoveryStore.save(
          RecoveryBundle(
            savedAtIso: nowIso,
            tabs: snapshots,
          ),
        );
        if (changedTabs.isNotEmpty) {
          final created = await _recoveryStore.saveHistorySnapshots(
            changedTabs.map((p) => p.$2).toList(growable: false),
            savedAtIso: nowIso,
            maxPerProject: settings.maxAutoSavesPerProject,
          );
          for (var i = 0; i < changedTabs.length && i < created.length; i++) {
            final tab = changedTabs[i].$1;
            final entry = created[i];
            _lastAutoSavedRevisionByTabId[tab.id] =
                tab.controller.changeRevision;
            await settings.recordRecentProject(
              RecentProjectEntry(
                projectKey: entry.projectKey,
                title: entry.title,
                fileName: entry.fileName,
                filePath: entry.projectFilePath,
                autoSaveSnapshotId: entry.id,
                autoSaveFilePath: entry.storagePath,
                updatedAtIso: entry.savedAtIso,
                isAutoSave: true,
              ),
            );
          }
        }
      }
    } catch (_) {
      // Silent background auto-save.
    } finally {
      _autoSaveInFlight = false;
    }
  }

  Future<void> _checkPendingRecovery() async {
    if (_recoveryPromptShown || !mounted) return;
    _recoveryPromptShown = true;
    final bundle = await _recoveryStore.load();
    if (bundle == null || bundle.tabs.isEmpty || !mounted) return;

    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final shouldRestore = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('recovery_dialog'),
        title: Row(
          children: [
            Icon(Icons.restore_page_outlined, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(s.recoveryDialogTitle)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(s.recoveryDialogBody(bundle.tabs.length)),
        ),
        actions: [
          TextButton(
            key: const ValueKey('recovery_discard_btn'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.recoveryDiscardAction),
          ),
          FilledButton(
            key: const ValueKey('recovery_restore_btn'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.recoveryRestoreAction),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (shouldRestore == true) {
      var restoredCount = 0;
      for (final snap in bundle.tabs) {
        final useCurrent = restoredCount == 0 &&
            _controller.allItems.isEmpty &&
            !_controller.isDirty;
        final targetTab = useCurrent ? _tabManager.activeTab : _tabManager.createNewTab();
        try {
          await targetTab.controller.loadProjectJson(
            snap.projectJson,
            fileName: snap.fileName,
          );
          targetTab.controller.markDirty();
          restoredCount++;
        } catch (_) {
          if (!useCurrent) {
            final idx = _tabManager.tabs.indexOf(targetTab);
            if (idx >= 0) _tabManager.closeTabAt(idx);
          }
        }
      }
      await _recoveryStore.clear();
      if (mounted && restoredCount > 0) {
        _showSnack(s.recoveryRestoredMessage(restoredCount));
      }
    } else {
      await _recoveryStore.clear();
    }
  }

  @override
  void dispose() {
    _autoSaveTimer?.cancel();
    _lifecycleListener?.dispose();
    _boundSettings?.removeListener(_onSettingsChanged);
    _tabManager.removeListener(_onTabManagerChanged);
    _tabManager.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _onTabManagerChanged() {
    final err = _controller.lastError;
    if (err != null && err != _lastShownError && mounted) {
      _lastShownError = err;
      _showSnack(err, isError: true);
    } else if (err == null) {
      _lastShownError = null;
    }
    _syncWindowTitle();
  }

  void _syncWindowTitle() {
    if (!mounted) return;
    final s = _boundSettings?.strings ?? AppSettingsScope.stringsOf(context);
    final tab = _tabManager.activeTab;
    final rawTitle = tab.displayTitle(s);
    final title = tab.isDirty
        ? '*$rawTitle — Open Stitch Studio'
        : '$rawTitle — Open Stitch Studio';
    if (title == _lastWindowTitle) return;
    _lastWindowTitle = title;
    SystemChrome.setApplicationSwitcherDescription(
      ApplicationSwitcherDescription(label: title),
    );
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: TextStyle(
            color: isError ? cs.onErrorContainer : cs.onSurface,
          ),
        ),
        backgroundColor: isError ? cs.errorContainer : cs.surfaceContainerHigh,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  bool _isTextInputFocused() {
    final focusContext = FocusManager.instance.primaryFocus?.context;
    if (focusContext == null) return false;
    if (focusContext.widget is EditableText) return true;
    return focusContext.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (_isTextInputFocused()) return KeyEventResult.ignored;

    final key = event.logicalKey;
    final hw = HardwareKeyboard.instance;
    final pressed = hw.logicalKeysPressed;
    final isCtrl = hw.isControlPressed ||
        hw.isMetaPressed ||
        pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight) ||
        pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight);
    final isShift = hw.isShiftPressed ||
        pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight);
    final isAlt = hw.isAltPressed ||
        pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight);

    // Live rebindable shortcut lookup for all 32 StudioShortcutAction entries.
    final sm = _boundSettings?.shortcuts ?? ShortcutMap.defaults;
    bool matchAction(StudioShortcutAction action) => sm
        .bindingFor(action)
        .matches(key, ctrl: isCtrl, shift: isShift, alt: isAlt);

    if (matchAction(StudioShortcutAction.toggleWireframe)) {
      _controller.toggleWireframeMode();
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.redo)) {
      _controller.redo();
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.undo)) {
      _controller.undo();
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.cut)) {
      if (_controller.hasUnlockedSelection && !_controller.isBusy) {
        _controller.cutSelectedObjects();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.copy)) {
      if (_controller.canCopy && !_controller.isBusy) {
        _controller.copySelectedObjects();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.pasteInPlace)) {
      if (_controller.canPaste && !_controller.isBusy) {
        _controller.pasteFromClipboard(inPlace: true);
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.paste)) {
      if (_controller.canPaste && !_controller.isBusy) {
        _controller.pasteFromClipboard(inPlace: false);
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.transformAgain)) {
      if (_controller.canTransformAgain && !_controller.isBusy) {
        _controller.transformAgain();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.duplicate)) {
      if (_controller.hasUnlockedSelection && !_controller.isBusy) {
        _controller.duplicateSelectedObjects();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.selectAll)) {
      if (_controller.activeItems.isNotEmpty) {
        _controller.selectAllActiveObjects();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.joinPaths)) {
      if (_controller.canJoinNodes && !_controller.isBusy) {
        _controller.joinSelectedPathsOrEndpoints();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.ungroup)) {
      if (_controller.canUngroupSelection && !_controller.isBusy) {
        _controller.ungroupSelectedObjects();
      }
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.group)) {
      if (_controller.selectedItems.length >= 2 && !_controller.isBusy) {
        _controller.groupSelectedObjects();
      }
      return KeyEventResult.handled;
    }

    if (isCtrl && key == LogicalKeyboardKey.keyS) {
      if (_controller.canSaveProject && !_controller.isBusy) {
        if (isShift) {
          _saveProjectAs();
        } else {
          _saveProject();
        }
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyN) {
      if (!_controller.isBusy) {
        _newProject();
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyW) {
      _closeTab(_tabManager.activeIndex);
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyO) {
      if (!_controller.isBusy) {
        _openProject();
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.bracketRight) {
      if (_controller.selectedObjectIds.isNotEmpty && !_controller.isBusy) {
        _controller.arrangeSelectedObjects(
          isShift ? ZOrderAction.bringToFront : ZOrderAction.bringForward,
        );
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.bracketLeft) {
      if (_controller.selectedObjectIds.isNotEmpty && !_controller.isBusy) {
        _controller.arrangeSelectedObjects(
          isShift ? ZOrderAction.sendToBack : ZOrderAction.sendBackward,
        );
      }
      return KeyEventResult.handled;
    }
    if (isCtrl &&
        (key == LogicalKeyboardKey.equal ||
            key == LogicalKeyboardKey.numpadAdd)) {
      _canvasController.zoomIn();
      return KeyEventResult.handled;
    }
    if (isCtrl &&
        (key == LogicalKeyboardKey.minus ||
            key == LogicalKeyboardKey.numpadSubtract)) {
      _canvasController.zoomOut();
      return KeyEventResult.handled;
    }
    if (isCtrl &&
        (key == LogicalKeyboardKey.digit0 ||
            key == LogicalKeyboardKey.numpad0)) {
      _canvasController.fitHoop();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_controller.canFinishBezierOpen) {
        _controller.commitBezierDraft(closed: false);
        return KeyEventResult.handled;
      }
      if (_controller.canFinishDraft) {
        _controller.commitDraft();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.escape) {
      if (_controller.isInIsolationMode) {
        _controller.exitIsolationMode();
      } else if (_controller.isBezierDraft) {
        _controller.cancelBezierDraft();
      } else if (_controller.isDrawingDraft) {
        _controller.cancelDraft();
      } else if (_controller.activeTool == StudioTool.nodeEdit &&
          _controller.selectedNodeHandle != null) {
        _controller.selectNodeHandle(null);
      } else {
        _controller.clearSelection();
        _controller.setActiveTool(StudioTool.select);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.backspace && _controller.isBezierDraft) {
      _controller.removeLastBezierDraftAnchor();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.backspace && _controller.isDrawingDraft) {
      _controller.removeLastDraftPoint();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.delete ||
        key == LogicalKeyboardKey.backspace) {
      if (_controller.activeTool == StudioTool.nodeEdit &&
          _controller.selectedNodeHandle != null) {
        _controller.deleteSelectedNodeVertex();
        return KeyEventResult.handled;
      }
      if (_controller.selectedObjectIds.isNotEmpty) {
        _controller.excludeSelectedObjects();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.space &&
        _controller.simulatorVisible &&
        !_controller.isDrawingTool) {
      _controller.toggleSimulatorPlayback();
      return KeyEventResult.handled;
    }

    // Rebindable tool actions (placed before isCtrl guard so custom chords work).
    if (matchAction(StudioShortcutAction.toolSelect)) {
      _controller.setActiveTool(StudioTool.select);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolNodeEdit)) {
      _controller.setActiveTool(StudioTool.nodeEdit);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolText)) {
      _controller.setActiveTool(StudioTool.drawText);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolEyedropper)) {
      _controller.setActiveTool(StudioTool.eyedropper);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolKnife)) {
      if (_controller.workspaceMode != StudioWorkspaceMode.vector) {
        _controller.setWorkspaceMode(StudioWorkspaceMode.vector);
      }
      _controller.setActiveTool(StudioTool.knife);
      return KeyEventResult.handled;
    }
    if (_controller.workspaceMode == StudioWorkspaceMode.vector) {
      if (matchAction(StudioShortcutAction.toolBezier)) {
        _controller.setActiveTool(StudioTool.drawBezier);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolPencil)) {
        _controller.setActiveTool(StudioTool.drawPencil);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolPathEraser)) {
        _controller.setActiveTool(StudioTool.pathEraser);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolRect)) {
        _controller.setActiveTool(StudioTool.drawRect);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolEllipse)) {
        _controller.setActiveTool(StudioTool.drawEllipse);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolPolygon)) {
        _controller.setActiveTool(StudioTool.drawPolygon);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolLine)) {
        _controller.setActiveTool(StudioTool.drawLine);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolArc)) {
        _controller.setActiveTool(StudioTool.drawArc);
        return KeyEventResult.handled;
      }
      if (matchAction(StudioShortcutAction.toolSpiral)) {
        _controller.setActiveTool(StudioTool.drawSpiral);
        return KeyEventResult.handled;
      }
    }
    if (matchAction(StudioShortcutAction.toolEraser)) {
      _controller.setActiveTool(StudioTool.eraser);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolRunning)) {
      _controller.setActiveTool(StudioTool.drawRunning);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolSatin)) {
      _controller.setActiveTool(StudioTool.drawSatin);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolTatami)) {
      _controller.setActiveTool(StudioTool.drawTatami);
      return KeyEventResult.handled;
    }
    if (matchAction(StudioShortcutAction.toolPan)) {
      _controller.setActiveTool(StudioTool.pan);
      return KeyEventResult.handled;
    }

    if (isCtrl) return KeyEventResult.ignored;

    // Non-rebindable Box Select fallback.
    if (_controller.workspaceMode == StudioWorkspaceMode.vector) {
      if (key == LogicalKeyboardKey.keyM) {
        _controller.setActiveTool(StudioTool.boxSelect);
        return KeyEventResult.handled;
      }
    } else if (key == LogicalKeyboardKey.keyB) {
      _controller.setActiveTool(StudioTool.boxSelect);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  Future<_UnsavedChoice> _confirmUnsavedChangesDialog({
    required String message,
  }) async {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final choice = await showDialog<_UnsavedChoice>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('confirm_unsaved_dialog'),
        title: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(s.unsavedChangesTitle)),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(message),
        ),
        actions: [
          TextButton(
            key: const ValueKey('confirm_unsaved_cancel'),
            onPressed: () => Navigator.of(ctx).pop(_UnsavedChoice.cancel),
            child: Text(s.actionCancel),
          ),
          TextButton(
            key: const ValueKey('confirm_unsaved_dont_save'),
            onPressed: () => Navigator.of(ctx).pop(_UnsavedChoice.dontSave),
            child: Text(s.actionDontSave),
          ),
          FilledButton(
            key: const ValueKey('confirm_unsaved_save'),
            onPressed: () => Navigator.of(ctx).pop(_UnsavedChoice.save),
            child: Text(s.actionSave),
          ),
        ],
      ),
    );
    return choice ?? _UnsavedChoice.cancel;
  }

  Future<bool> _confirmCanReplaceActiveTab() async {
    final tab = _tabManager.activeTab;
    if (!tab.isDirty || tab.controller.allItems.isEmpty) return true;
    final s = AppSettingsScope.stringsOf(context);
    final choice = await _confirmUnsavedChangesDialog(
      message: s.unsavedReplaceProjectBody(tab.displayTitle(s)),
    );
    switch (choice) {
      case _UnsavedChoice.cancel:
        return false;
      case _UnsavedChoice.dontSave:
        return true;
      case _UnsavedChoice.save:
        return _saveProjectForTab(tab);
    }
  }

  Future<void> _importFile() async {
    if (!await _confirmCanReplaceActiveTab() || !mounted) return;
    final s = AppSettingsScope.stringsOf(context);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'svg'],
        dialogTitle: s.selectPngSvgDialogTitle,
      );
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      final lower = file.name.toLowerCase();

      if (lower.endsWith('.svg')) {
        final svgText = utf8.decode(bytes);
        await _controller.importSvgText(svgText, fileName: file.name);
      } else {
        await _controller.importImageBytes(bytes, fileName: file.name);
      }
    } catch (e) {
      _showSnack(s.failedToLoadImage(e), isError: true);
    }
  }

  Future<void> _loadSample() async {
    if (!await _confirmCanReplaceActiveTab() || !mounted) return;
    await _controller.loadBuiltInSample();
  }

  Future<bool> _saveProjectForTab(ProjectTab tab) async {
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;
    try {
      final prevProjectId = tab.controller.projectId;
      final fileName = '${tab.controller.designLabel.toLowerCase()}.ostitch';
      final saved = await tab.controller.saveProject(
        dialogTitle: s.saveProjectDialogTitle,
      );
      if (saved != null) {
        _lastAutoSavedRevisionByTabId.remove(tab.id);
        await settings.recordRecentProject(
          RecentProjectEntry(
            projectKey: tab.controller.projectId,
            title: tab.controller.sourceFileName ?? fileName,
            fileName: tab.controller.sourceFileName ?? fileName,
            filePath: tab.controller.projectFilePath,
            updatedAtIso: DateTime.now().toUtc().toIso8601String(),
            isAutoSave: false,
          ),
          replaceProjectKey: prevProjectId,
        );
        if (!_tabManager.hasAnyDirtyTab) {
          await _recoveryStore.clear();
        }
        if (mounted) {
          _showSnack(s.savedProjectMessage(fileName));
        }
        return true;
      }
      return false;
    } catch (e) {
      if (mounted) {
        _showSnack(s.projectSaveFailed(e), isError: true);
      }
      return false;
    }
  }

  Future<void> _saveProject() => _saveProjectForTab(_tabManager.activeTab);

  Future<void> _openProject() async {
    if (!await _confirmCanReplaceActiveTab() || !mounted) return;
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;
    try {
      final doc = await _controller.openProject(
        dialogTitle: s.openProjectDialogTitle,
      );
      if (doc == null) return;
      if ((doc.machinePresetId == MachinePresets.customId ||
              !settings.availableMachinePresets
                  .any((p) => p.id == doc.machinePresetId)) &&
          doc.customHoopWidthMm != null &&
          doc.customHoopHeightMm != null) {
        await settings.setCustomHoopSize(
          widthMm: doc.customHoopWidthMm,
          heightMm: doc.customHoopHeightMm,
        );
      } else {
        await settings.setMachinePresetId(doc.machinePresetId);
      }
      final displayName =
          _controller.sourceFileName ?? '${doc.designLabel.toLowerCase()}.ostitch';
      await settings.recordRecentProject(
        RecentProjectEntry(
          projectKey: _controller.projectId,
          title: displayName,
          fileName: displayName,
          filePath: _controller.projectFilePath,
          updatedAtIso: DateTime.now().toUtc().toIso8601String(),
          isAutoSave: false,
        ),
      );
      _showSnack(s.openedProjectMessage(displayName));
    } catch (e) {
      _showSnack(s.projectOpenFailed(e), isError: true);
    }
  }

  Future<void> _openRecentProject(RecentProjectEntry entry) async {
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;

    // Focus existing tab if this project is already open.
    final entryPathKey =
        (entry.filePath != null && entry.filePath!.trim().isNotEmpty)
            ? canonicalProjectPathKey(entry.filePath!)
            : null;
    for (var i = 0; i < _tabManager.tabs.length; i++) {
      final tab = _tabManager.tabs[i];
      if (tab.controller.projectId == entry.projectKey) {
        _tabManager.selectTab(i);
        return;
      }
      final tabPath = tab.controller.projectFilePath;
      if (entryPathKey != null &&
          tabPath != null &&
          tabPath.trim().isNotEmpty &&
          canonicalProjectPathKey(tabPath) == entryPathKey) {
        _tabManager.selectTab(i);
        return;
      }
    }

    String? jsonText;
    try {
      if (entry.isAutoSave && entry.autoSaveSnapshotId != null) {
        jsonText = await _recoveryStore.loadHistoryProjectJson(
          entry.autoSaveSnapshotId!,
        );
      } else if (entry.filePath != null && entry.filePath!.trim().isNotEmpty) {
        final reader = widget.startupFileReader ?? readStartupProjectFileText;
        jsonText = await reader(entry.filePath!);
      }
    } catch (_) {
      jsonText = null;
    }

    if (!mounted) return;
    if (jsonText == null || jsonText.isEmpty) {
      _showSnack(s.recentFileNotFound(entry.title), isError: true);
      return;
    }

    final active = _tabManager.activeTab;
    final canReuseActive = active.controller.allItems.isEmpty &&
        !active.isDirty &&
        active.controller.sourceFileName == null;
    final targetTab =
        canReuseActive ? active : _tabManager.createNewTab(switchTo: true);
    try {
      final doc = await targetTab.controller.loadProjectJson(
        jsonText,
        fileName: entry.fileName,
        filePath: entry.filePath,
        projectId: entry.projectKey,
      );
      if (!mounted) return;
      if ((doc.machinePresetId == MachinePresets.customId ||
              !settings.availableMachinePresets
                  .any((p) => p.id == doc.machinePresetId)) &&
          doc.customHoopWidthMm != null &&
          doc.customHoopHeightMm != null) {
        await settings.setCustomHoopSize(
          widthMm: doc.customHoopWidthMm,
          heightMm: doc.customHoopHeightMm,
        );
      } else {
        await settings.setMachinePresetId(doc.machinePresetId);
      }
      if (entry.isAutoSave) {
        targetTab.controller.markDirty();
        _showSnack(s.recentSnapshotRestored(entry.title));
      } else {
        _showSnack(
          s.openedProjectMessage(entry.fileName ?? entry.title),
        );
      }
    } catch (e) {
      if (!canReuseActive) {
        final idx = _tabManager.tabs.indexOf(targetTab);
        if (idx >= 0) _tabManager.closeTabAt(idx);
      }
      if (mounted) {
        _showSnack(s.projectOpenFailed(e), isError: true);
      }
    }
  }

  Future<void> _openAutoSaveHistoryEntry(AutoSaveHistoryEntry entry) async {
    await _openRecentProject(
      RecentProjectEntry(
        projectKey: entry.projectKey,
        title: entry.title,
        fileName: entry.fileName,
        filePath: entry.projectFilePath,
        autoSaveSnapshotId: entry.id,
        autoSaveFilePath: entry.storagePath,
        updatedAtIso: entry.savedAtIso,
        isAutoSave: true,
      ),
    );
  }

  Future<void> _exportFormat(EmbroideryExportFormat format) async {
    final s = AppSettingsScope.stringsOf(context);
    try {
      final bytes = await _controller.exportBytes(format);
      final fileName =
          '${_controller.designLabel.toLowerCase()}${format.extension}';
      final dialogTitle = switch (format) {
        EmbroideryExportFormat.pes => s.exportPesDialogTitle,
        EmbroideryExportFormat.dst => s.exportDstDialogTitle,
        EmbroideryExportFormat.jef => s.exportJefDialogTitle,
        EmbroideryExportFormat.exp => s.exportExpDialogTitle,
        EmbroideryExportFormat.vp3 => s.exportVp3DialogTitle,
        EmbroideryExportFormat.xxx => s.exportXxxDialogTitle,
        EmbroideryExportFormat.hus => s.exportHusDialogTitle,
        EmbroideryExportFormat.svg => s.exportSvgDialogTitle,
      };
      final saved = await FilePicker.saveFile(
        dialogTitle: dialogTitle,
        fileName: fileName,
        bytes: bytes,
      );
      if (saved != null) {
        _showSnack(s.exportedFileMessage(fileName, bytes.length));
      }
    } catch (e) {
      _showSnack(s.exportFailed(e), isError: true);
    }
  }

  Future<void> _exportPng() async {
    final s = AppSettingsScope.stringsOf(context);
    var scale = 2.0;
    var transparentBg = true;
    var renderStitches = _controller.workspaceMode == StudioWorkspaceMode.stitch &&
        _controller.canExportStitches;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          key: const ValueKey('export_png_dialog'),
          title: Text(s.exportPngDialogTitle),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  s.exportPngScaleLabel,
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 6),
                SegmentedButton<double>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 1.0, label: Text('1x (72)')),
                    ButtonSegment(value: 2.0, label: Text('2x (150)')),
                    ButtonSegment(value: 4.0, label: Text('4x (300)')),
                  ],
                  selected: {scale},
                  onSelectionChanged: (set) =>
                      setDialogState(() => scale = set.first),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    s.exportPngTransparentBg,
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: transparentBg,
                  onChanged: (v) => setDialogState(() => transparentBg = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    s.exportPngRenderStitches,
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: renderStitches,
                  onChanged: _controller.canExportStitches
                      ? (v) => setDialogState(() => renderStitches = v)
                      : null,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(s.actionCancel),
            ),
            FilledButton(
              key: const ValueKey('export_png_confirm_btn'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(s.exportShort),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final bytes = await _controller.exportPngBytes(
        scale: scale,
        transparentBackground: transparentBg,
        renderStitches: renderStitches,
      );
      final fileName = '${_controller.designLabel.toLowerCase()}.png';
      final saved = await FilePicker.saveFile(
        dialogTitle: s.exportPngDialogTitle,
        fileName: fileName,
        bytes: bytes,
      );
      if (saved != null) {
        _showSnack(s.exportedFileMessage(fileName, bytes.length));
      }
    } catch (e) {
      _showSnack(s.exportFailed(e), isError: true);
    }
  }

  Future<void> _exportProductionWorksheet() async {
    final s = AppSettingsScope.stringsOf(context);
    try {
      final html = await _controller.exportProductionWorksheetHtml(strings: s);
      final bytes = Uint8List.fromList(utf8.encode(html));
      final fileName =
          '${_controller.designLabel.toLowerCase()}_worksheet.html';
      final saved = await FilePicker.saveFile(
        dialogTitle: s.exportWorksheetDialogTitle,
        fileName: fileName,
        bytes: bytes,
      );
      if (saved != null) {
        _showSnack(s.exportedFileMessage(fileName, bytes.length));
      }
    } catch (e) {
      _showSnack(s.exportFailed(e), isError: true);
    }
  }

  void _newProject() {
    _tabManager.createNewTab(switchTo: true);
  }

  Future<void> _closeTab(int index) async {
    final tabs = _tabManager.tabs;
    if (index < 0 || index >= tabs.length) return;
    final tab = tabs[index];
    if (tab.isDirty) {
      final s = AppSettingsScope.stringsOf(context);
      final choice = await _confirmUnsavedChangesDialog(
        message: s.unsavedCloseTabBody(tab.displayTitle(s)),
      );
      if (!mounted) return;
      switch (choice) {
        case _UnsavedChoice.cancel:
          return;
        case _UnsavedChoice.save:
          final saved = await _saveProjectForTab(tab);
          if (!saved || !mounted) return;
        case _UnsavedChoice.dontSave:
          break;
      }
    }
    _tabManager.closeTabAt(index);
    if (!_tabManager.hasAnyDirtyTab) {
      await _recoveryStore.clear();
    }
  }

  Future<bool> _confirmCanExitApp() async {
    final dirty = _tabManager.dirtyTabs;
    if (dirty.isEmpty) {
      await _recoveryStore.clear();
      return true;
    }
    if (!mounted) return false;
    final s = AppSettingsScope.stringsOf(context);
    final singleName = dirty.length == 1 ? dirty.first.displayTitle(s) : null;
    final choice = await _confirmUnsavedChangesDialog(
      message: s.unsavedExitAppBody(dirty.length, singleName),
    );
    switch (choice) {
      case _UnsavedChoice.cancel:
        return false;
      case _UnsavedChoice.dontSave:
        await _recoveryStore.clear();
        return true;
      case _UnsavedChoice.save:
        for (final tab in dirty) {
          final saved = await _saveProjectForTab(tab);
          if (!saved) return false;
        }
        await _recoveryStore.clear();
        return true;
    }
  }

  Future<AppExitResponse> _handleAppExitRequested() async {
    final allowed = await _confirmCanExitApp();
    return allowed ? AppExitResponse.exit : AppExitResponse.cancel;
  }

  Future<void> _requestExit() async {
    final allowed = await _confirmCanExitApp();
    if (!allowed || !mounted) return;
    (widget.onExit ?? SystemNavigator.pop)();
  }

  Future<void> _saveProjectAs() => _saveProject();

  Future<void> _runBooleanFromMenu(BooleanOpKind op) async {
    final s = AppSettingsScope.stringsOf(context);
    final ok = await _controller.applyBooleanOp(op);
    if (!ok && mounted) {
      _showSnack(s.booleanEmptyResultMessage);
    }
  }

  Future<void> _runPathfinderFromMenu(PathfinderOpKind op) async {
    final s = AppSettingsScope.stringsOf(context);
    final ok = await _controller.applyPathfinderOp(op);
    if (!ok && mounted) {
      _showSnack(s.booleanEmptyResultMessage);
    }
  }

  Future<void> _runSimplifyFromMenu() async {
    final s = AppSettingsScope.stringsOf(context);
    final res = await _controller.simplifySelectedObjects(0.25);
    if (!mounted) return;
    final msg = res.afterNodes < res.beforeNodes
        ? s.simplifiedNodesMessage(res.beforeNodes, res.afterNodes)
        : s.simplifyNoChangeMessage;
    _showSnack(msg);
  }

  Future<void> _openOffsetPathDialog() async {
    final s = AppSettingsScope.stringsOf(context);
    var deltaMm = 2.0;
    var keepOriginal = true;
    final textCtrl = TextEditingController(text: deltaMm.toStringAsFixed(1));
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            key: const ValueKey('offset_path_dialog'),
            title: Text(s.offsetPathDialogTitle),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    s.offsetDistanceTooltip,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final preset in const [-2.0, -1.0, 1.0, 2.0, 3.0])
                        ChoiceChip(
                          label: Text(
                            preset > 0
                                ? '+${preset.toStringAsFixed(0)} mm'
                                : '${preset.toStringAsFixed(0)} mm',
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: (deltaMm - preset).abs() < 0.05,
                          onSelected: (_) {
                            setDialogState(() {
                              deltaMm = preset;
                              textCtrl.text = preset.toStringAsFixed(1);
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          s.offsetDistanceLabel,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      SizedBox(
                        width: 90,
                        child: TextField(
                          key: const ValueKey('offset_dialog_distance_field'),
                          controller: textCtrl,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            isDense: true,
                            suffixText: 'mm',
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            final parsed =
                                double.tryParse(v.replaceAll(',', '.'));
                            if (parsed != null && parsed.isFinite) {
                              setDialogState(() {
                                deltaMm = parsed.clamp(-10.0, 15.0);
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: deltaMm.clamp(-10.0, 15.0),
                    min: -10.0,
                    max: 15.0,
                    divisions: 100,
                    onChanged: (v) {
                      setDialogState(() {
                        deltaMm = (v * 4).round() / 4;
                        textCtrl.text = deltaMm.toStringAsFixed(2);
                      });
                    },
                  ),
                  SwitchListTile(
                    key: const ValueKey('offset_dialog_keep_original'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      keepOriginal
                          ? s.offsetKeepOriginalLabel
                          : s.offsetReplaceOriginalLabel,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    value: keepOriginal,
                    onChanged: (v) => setDialogState(() => keepOriginal = v),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(s.actionCancel),
              ),
              FilledButton(
                key: const ValueKey('offset_dialog_apply'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(s.offsetPathApplyAction),
              ),
            ],
          );
        },
      ),
    );
    textCtrl.dispose();
    if (confirmed != true || !mounted) return;
    final count = await _controller.offsetSelectedObjects(
      deltaMm: deltaMm,
      keepOriginal: keepOriginal,
    );
    if (!mounted) return;
    _showSnack(
      count > 0 ? s.offsetPathSuccessMessage(count) : s.offsetPathEmptyMessage,
    );
  }

  Future<void> _expandStrokeFromMenu() async {
    final s = AppSettingsScope.stringsOf(context);
    final count = await _controller.expandSelectedStrokes();
    if (!mounted) return;
    _showSnack(
      count > 0 ? s.expandStrokeSuccessMessage(count) : s.expandStrokeEmptyMessage,
    );
  }

  void _resetWorkspaceLayout() {
    setState(() {
      _showSequencePanel = true;
      _showPropertiesPanel = true;
      _floatingSequence = false;
      _floatingProperties = false;
      _sequenceFraction = 0.42;
    });
    _canvasController.fitHoop();
  }

  void _applyWorkspacePreset(WorkspaceLayoutPreset preset) {
    setState(() {
      _showSequencePanel = preset.showSequencePanel;
      _showPropertiesPanel = preset.showPropertiesPanel;
      _floatingSequence = preset.floatingSequence;
      _floatingProperties = preset.floatingProperties;
      _sequenceFraction = preset.sequenceFraction;
    });
    _controller.setNavigatorMinimap(preset.showNavigatorMinimap);
    _controller.setWorkspaceMode(preset.workspaceMode);
  }

  Future<void> _saveCurrentWorkspacePreset() async {
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.menuSaveWorkspacePreset),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(
            isDense: true,
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(s.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: Text(s.actionSave),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.trim().isEmpty) return;
    await settings.saveWorkspacePreset(
      WorkspaceLayoutPreset(
        id: 'ws_${DateTime.now().millisecondsSinceEpoch}',
        name: name.trim(),
        showSequencePanel: _showSequencePanel,
        showPropertiesPanel: _showPropertiesPanel,
        showNavigatorMinimap: _controller.showNavigatorMinimap,
        floatingSequence: _floatingSequence,
        floatingProperties: _floatingProperties,
        sequenceFraction: _sequenceFraction,
        workspaceMode: _controller.workspaceMode,
      ),
    );
  }

  Future<void> _openSettings() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700, maxHeight: 760),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SettingsScreen(
              onBack: () => Navigator.of(ctx).pop(),
              recoveryStore: _recoveryStore,
              onRestoreAutoSave: (entry) async {
                Navigator.of(ctx).pop();
                await _openAutoSaveHistoryEntry(entry);
              },
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Focus(
      focusNode: _shortcutFocusNode,
      autofocus: true,
      onKeyEvent: _handleKeyEvent,
      child: Scaffold(
        body: ListenableBuilder(
          listenable: _tabManager,
          builder: (context, _) {
            final c = _controller;
            final cc = _canvasController;
            return Column(
              children: [
                // 0. Classic Desktop Menu Bar (28 px)
                DesktopMenuBar(
                  controller: c,
                  showSequencePanel: _showSequencePanel,
                  showPropertiesPanel: _showPropertiesPanel,
                  onNewProject: _newProject,
                  onOpenProject: _openProject,
                  onSaveProject: _saveProject,
                  onSaveProjectAs: _saveProjectAs,
                  onImportFile: _importFile,
                  onExportFormat: _exportFormat,
                  onExportPng: _exportPng,
                  onExportWorksheet: _exportProductionWorksheet,
                  onOpenSettings: _openSettings,
                  onExit: _requestExit,
                  onZoomIn: cc.zoomIn,
                  onZoomOut: cc.zoomOut,
                  onFitHoop: cc.fitHoop,
                  onRunBoolean: _runBooleanFromMenu,
                  onRunPathfinder: _runPathfinderFromMenu,
                  onSimplifyPath: _runSimplifyFromMenu,
                  onOffsetPath: _openOffsetPathDialog,
                  onExpandStroke: _expandStrokeFromMenu,
                  onToggleSequencePanel: () => setState(
                    () => _showSequencePanel = !_showSequencePanel,
                  ),
                  onTogglePropertiesPanel: () => setState(
                    () => _showPropertiesPanel = !_showPropertiesPanel,
                  ),
                  floatingSequence: _floatingSequence,
                  floatingProperties: _floatingProperties,
                  onToggleFloatSequence: () => setState(() {
                    _floatingSequence = !_floatingSequence;
                    if (_floatingSequence) _showSequencePanel = true;
                  }),
                  onToggleFloatProperties: () => setState(() {
                    _floatingProperties = !_floatingProperties;
                    if (_floatingProperties) _showPropertiesPanel = true;
                  }),
                  workspacePresets:
                      AppSettingsScope.of(context).allWorkspacePresets,
                  onApplyWorkspacePreset: _applyWorkspacePreset,
                  onSaveWorkspacePreset: _saveCurrentWorkspacePreset,
                  onResetWorkspaceLayout: _resetWorkspaceLayout,
                  onShowShortcuts: () => showKeyboardShortcutsDialog(context),
                  onShowAbout: () => showAboutStudioDialog(context),
                  onToggleSnapToGrid: () {
                    final settings = AppSettingsScope.of(context);
                    final next = !settings.snapToGrid;
                    settings.setSnapToGrid(next);
                    c.setSnapToGrid(next);
                  },
                  onToggleSnapToPoints: () {
                    final settings = AppSettingsScope.of(context);
                    final next = !settings.snapToPoints;
                    settings.setSnapToPoints(next);
                    c.setSnapToPoints(next);
                  },
                  onSelectGridSpacing: (mm) {
                    final settings = AppSettingsScope.of(context);
                    if (mm <= 0) {
                      settings.setSnapToGrid(false);
                      c.setSnapToGrid(false);
                    } else {
                      settings.setGridSpacingMm(mm);
                      settings.setSnapToGrid(true);
                      c.setGridSpacingMm(mm);
                      c.setSnapToGrid(true);
                    }
                  },
                  recentProjects:
                      AppSettingsScope.of(context).recentProjects,
                  onOpenRecentProject: _openRecentProject,
                  onClearRecentProjects: () {
                    AppSettingsScope.of(context).clearRecentProjects();
                  },
                ),

                // 1. Responsive Multi-Row Top Menu / Mode Bar
                TopMenuBar(
                  controller: c,
                  onImportFile: _importFile,
                  onLoadSample: _loadSample,
                  onOpenProject: _openProject,
                  onSaveProject: _saveProject,
                  onExportFormat: _exportFormat,
                  onExportPng: _exportPng,
                  onExportWorksheet: _exportProductionWorksheet,
                  onOpenSettings: _openSettings,
                ),

                // 1b. Multi-Project Tab Bar (32 px)
                ProjectTabBar(
                  manager: _tabManager,
                  onSelectTab: _tabManager.selectTab,
                  onCloseTab: _closeTab,
                  onNewTab: _newProject,
                ),

                // 2. Main Docked Workspace
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, wsConstraints) {
                      final maxW = wsConstraints.maxWidth;
                      final rightPanelWidth = maxW < 860
                          ? (maxW * 0.28).clamp(216.0, 246.0)
                          : maxW < 1100
                              ? (maxW * 0.30).clamp(240.0, 320.0)
                              : 340.0;

                      final dockSeq = _showSequencePanel && !_floatingSequence;
                      final dockProps =
                          _showPropertiesPanel && !_floatingProperties;
                      final s = AppSettingsScope.stringsOf(context);

                      return Stack(
                        children: [
                          Row(
                            children: [
                              // Left Vertical Toolbar (50 px)
                              ToolRail(
                                controller: c,
                                onZoomIn: cc.zoomIn,
                                onZoomOut: cc.zoomOut,
                                onFitHoop: cc.fitHoop,
                                onCenterInHoop: c.centerInHoop,
                              ),

                              // Center Infinite Millimeter Hoop Canvas + optional Simulator bar
                              Expanded(
                                child: Column(
                                  children: [
                                    Expanded(
                                      child: StudioCanvas(
                                        controller: c,
                                        canvasController: cc,
                                        onImportFile: _importFile,
                                        onLoadSample: _loadSample,
                                        onCanvasPointerDown: () {
                                          if (_isTextInputFocused()) {
                                            FocusManager.instance.primaryFocus
                                                ?.unfocus();
                                          }
                                          _shortcutFocusNode.requestFocus();
                                        },
                                      ),
                                    ),
                                    if (c.simulatorVisible)
                                      SimulatorBar(controller: c),
                                  ],
                                ),
                              ),

                              // Right Split Panel (responsive width, collapsible)
                              if (dockSeq || dockProps)
                                Container(
                                  width: rightPanelWidth,
                                  decoration: BoxDecoration(
                                    border: Border(
                                      left: BorderSide(color: cs.outlineVariant),
                                    ),
                                  ),
                                  child: !dockProps
                                      ? SequencePanel(controller: c)
                                      : !dockSeq
                                          ? InspectorPanel(controller: c)
                                          : LayoutBuilder(
                                              builder:
                                                  (context, rightConstraints) {
                                                final totalH =
                                                    rightConstraints.maxHeight;
                                                final minTop = totalH < 360
                                                    ? totalH * 0.35
                                                    : 140.0;
                                                final maxTop = totalH < 360
                                                    ? totalH * 0.65
                                                    : (totalH - 180.0)
                                                        .clamp(minTop, totalH);
                                                final topH =
                                                    (totalH * _sequenceFraction)
                                                        .clamp(minTop, maxTop);

                                                return Column(
                                                  children: [
                                                    SizedBox(
                                                      height: topH,
                                                      child: SequencePanel(
                                                        controller: c,
                                                      ),
                                                    ),
                                                    MouseRegion(
                                                      cursor: SystemMouseCursors
                                                          .resizeRow,
                                                      child: GestureDetector(
                                                        onVerticalDragUpdate:
                                                            (details) {
                                                          if (totalH <= 0) {
                                                            return;
                                                          }
                                                          setState(() {
                                                            _sequenceFraction =
                                                                ((topH +
                                                                            details
                                                                                .delta
                                                                                .dy) /
                                                                        totalH)
                                                                    .clamp(
                                                              0.22,
                                                              0.72,
                                                            );
                                                          });
                                                        },
                                                        child: Container(
                                                          height: 6,
                                                          color: cs
                                                              .outlineVariant
                                                              .withValues(
                                                            alpha: 0.45,
                                                          ),
                                                          alignment:
                                                              Alignment.center,
                                                          child: Container(
                                                            width: 32,
                                                            height: 2,
                                                            decoration:
                                                                BoxDecoration(
                                                              color: cs.outline,
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                1,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    Expanded(
                                                      child: InspectorPanel(
                                                        controller: c,
                                                      ),
                                                    ),
                                                  ],
                                                );
                                              },
                                            ),
                                ),
                            ],
                          ),
                          if (_showSequencePanel && _floatingSequence)
                            Positioned(
                              left: _floatingSeqOffset.dx,
                              top: _floatingSeqOffset.dy,
                              child: _FloatingPaletteFrame(
                                title: s.sequenceHeader,
                                dockTooltip: s.dockPanelTooltip,
                                width: 270,
                                height: 260,
                                onDrag: (d) => setState(
                                  () => _floatingSeqOffset += d,
                                ),
                                onDock: () => setState(
                                  () => _floatingSequence = false,
                                ),
                                onClose: () => setState(
                                  () => _showSequencePanel = false,
                                ),
                                child: SequencePanel(controller: c),
                              ),
                            ),
                          if (_showPropertiesPanel && _floatingProperties)
                            Positioned(
                              left: _floatingPropsOffset.dx,
                              top: _floatingPropsOffset.dy,
                              child: _FloatingPaletteFrame(
                                title: s.propertiesHeader,
                                dockTooltip: s.dockPanelTooltip,
                                width: 290,
                                height: 340,
                                onDrag: (d) => setState(
                                  () => _floatingPropsOffset += d,
                                ),
                                onDock: () => setState(
                                  () => _floatingProperties = false,
                                ),
                                onClose: () => setState(
                                  () => _showPropertiesPanel = false,
                                ),
                                child: InspectorPanel(controller: c),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),

                // 3. Bottom Status Bar (30 px)
                StatusBar(
                  controller: c,
                  canvasController: cc,
                  onOpenSettings: _openSettings,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FloatingPaletteFrame extends StatelessWidget {
  const _FloatingPaletteFrame({
    required this.title,
    required this.dockTooltip,
    required this.width,
    required this.height,
    required this.onDrag,
    required this.onDock,
    required this.onClose,
    required this.child,
  });

  final String title;
  final String dockTooltip;
  final double width;
  final double height;
  final ValueChanged<Offset> onDrag;
  final VoidCallback onDock;
  final VoidCallback onClose;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      elevation: 8,
      borderRadius: BorderRadius.circular(8),
      clipBehavior: Clip.antiAlias,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: cs.outline),
        ),
        child: Column(
          children: [
            GestureDetector(
              onPanUpdate: (d) => onDrag(d.delta),
              child: Container(
                height: 24,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                color: cs.surfaceContainerHighest,
                child: Row(
                  children: [
                    Icon(Icons.drag_indicator_rounded,
                        size: 14, color: cs.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Tooltip(
                      message: dockTooltip,
                      child: InkWell(
                        onTap: onDock,
                        child: const Icon(Icons.dock_rounded, size: 14),
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: onClose,
                      child: const Icon(Icons.close_rounded, size: 14),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}
