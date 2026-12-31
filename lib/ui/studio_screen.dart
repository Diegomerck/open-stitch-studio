import 'dart:convert';

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/machine_preset.dart';
import '../src/rust/geom/boolean.dart';
import '../studio/startup_file_loader.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_engine.dart';
import '../studio/studio_models.dart';
import 'app_settings.dart';
import 'desktop_menu_bar.dart';
import 'inspector_panel.dart';
import 'sequence_panel.dart';
import 'settings_screen.dart';
import 'simulator_bar.dart';
import 'status_bar.dart';
import 'studio_canvas.dart';
import 'tool_rail.dart';
import 'top_menu_bar.dart';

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

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  late final StudioController _controller;
  late final bool _ownsController;
  final StudioCanvasController _canvasController = StudioCanvasController();
  final FocusNode _shortcutFocusNode =
      FocusNode(debugLabel: 'StudioKeyboardShortcuts');

  double _sequenceFraction = 0.42;
  bool _showSequencePanel = true;
  bool _showPropertiesPanel = true;
  String? _lastShownError;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? StudioController(engine: widget.engine);
    _controller.addListener(_onControllerChanged);

    final startupPath = widget.initialProjectPath;
    if (startupPath != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _loadStartupProject(startupPath);
        }
      });
    }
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
      );
      if (!mounted) return;
      if (doc.machinePresetId == MachinePresets.customId &&
          doc.customHoopWidthMm != null &&
          doc.customHoopHeightMm != null) {
        await settings.setCustomHoopSize(
          widthMm: doc.customHoopWidthMm,
          heightMm: doc.customHoopHeightMm,
        );
      } else {
        await settings.setMachinePresetId(doc.machinePresetId);
      }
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
    _controller.updateMachinePreset(settings.machinePreset);
    _controller.setSnapToGrid(settings.snapToGrid);
    _controller.setSnapToPoints(settings.snapToPoints);
    _controller.setGridSpacingMm(settings.gridSpacingMm);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    if (_ownsController) {
      _controller.dispose();
    }
    _canvasController.dispose();
    _shortcutFocusNode.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final err = _controller.lastError;
    if (err != null && err != _lastShownError && mounted) {
      _lastShownError = err;
      _showSnack(err, isError: true);
    } else if (err == null) {
      _lastShownError = null;
    }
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

    if (isCtrl && key == LogicalKeyboardKey.keyZ) {
      if (isShift) {
        _controller.redo();
      } else {
        _controller.undo();
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyY) {
      _controller.redo();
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
    if (isCtrl && key == LogicalKeyboardKey.keyO) {
      if (!_controller.isBusy) {
        _openProject();
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyD) {
      if (_controller.hasUnlockedSelection && !_controller.isBusy) {
        _controller.duplicateSelectedObjects();
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyA) {
      if (_controller.activeItems.isNotEmpty) {
        _controller.selectAllActiveObjects();
      }
      return KeyEventResult.handled;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyG) {
      if (isShift) {
        if (_controller.canUngroupSelection && !_controller.isBusy) {
          _controller.ungroupSelectedObjects();
        }
      } else if (_controller.selectedItems.length >= 2 && !_controller.isBusy) {
        _controller.groupSelectedObjects();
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
      if (_controller.isBezierDraft) {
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

    if (isCtrl) return KeyEventResult.ignored;

    if (key == LogicalKeyboardKey.keyV) {
      _controller.setActiveTool(StudioTool.select);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyN) {
      _controller.setActiveTool(StudioTool.nodeEdit);
      return KeyEventResult.handled;
    }
    if (_controller.workspaceMode == StudioWorkspaceMode.vector) {
      if (key == LogicalKeyboardKey.keyB) {
        _controller.setActiveTool(StudioTool.drawBezier);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyM) {
        _controller.setActiveTool(StudioTool.boxSelect);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyU) {
        _controller.setActiveTool(StudioTool.drawRect);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyO) {
        _controller.setActiveTool(StudioTool.drawEllipse);
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.keyP) {
        _controller.setActiveTool(StudioTool.drawPolygon);
        return KeyEventResult.handled;
      }
    } else if (key == LogicalKeyboardKey.keyB) {
      _controller.setActiveTool(StudioTool.boxSelect);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyE) {
      _controller.setActiveTool(StudioTool.eraser);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyR) {
      _controller.setActiveTool(StudioTool.drawRunning);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyS) {
      _controller.setActiveTool(StudioTool.drawSatin);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF) {
      _controller.setActiveTool(StudioTool.drawTatami);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyH) {
      _controller.setActiveTool(StudioTool.pan);
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  Future<void> _importFile() async {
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

  Future<void> _saveProject() async {
    final s = AppSettingsScope.stringsOf(context);
    try {
      final fileName = '${_controller.designLabel.toLowerCase()}.ostitch';
      final saved = await _controller.saveProject(
        dialogTitle: s.saveProjectDialogTitle,
      );
      if (saved != null) {
        _showSnack(s.savedProjectMessage(fileName));
      }
    } catch (e) {
      _showSnack(s.projectSaveFailed(e), isError: true);
    }
  }

  Future<void> _openProject() async {
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;
    try {
      final doc = await _controller.openProject(
        dialogTitle: s.openProjectDialogTitle,
      );
      if (doc == null) return;
      if (doc.machinePresetId == MachinePresets.customId &&
          doc.customHoopWidthMm != null &&
          doc.customHoopHeightMm != null) {
        await settings.setCustomHoopSize(
          widthMm: doc.customHoopWidthMm,
          heightMm: doc.customHoopHeightMm,
        );
      } else {
        await settings.setMachinePresetId(doc.machinePresetId);
      }
      _showSnack(
        s.openedProjectMessage(
          _controller.sourceFileName ?? '${doc.designLabel.toLowerCase()}.ostitch',
        ),
      );
    } catch (e) {
      _showSnack(s.projectOpenFailed(e), isError: true);
    }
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

  void _newProject() {
    _controller.resetDocument();
    _canvasController.fitHoop();
  }

  Future<void> _saveProjectAs() => _saveProject();

  Future<void> _runBooleanFromMenu(BooleanOpKind op) async {
    final s = AppSettingsScope.stringsOf(context);
    final ok = await _controller.applyBooleanOp(op);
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

  void _resetWorkspaceLayout() {
    setState(() {
      _showSequencePanel = true;
      _showPropertiesPanel = true;
      _sequenceFraction = 0.42;
    });
    _canvasController.fitHoop();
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
          listenable: _controller,
          builder: (context, _) {
            return Column(
              children: [
                // 0. Classic Desktop Menu Bar (28 px)
                DesktopMenuBar(
                  controller: _controller,
                  showSequencePanel: _showSequencePanel,
                  showPropertiesPanel: _showPropertiesPanel,
                  onNewProject: _newProject,
                  onOpenProject: _openProject,
                  onSaveProject: _saveProject,
                  onSaveProjectAs: _saveProjectAs,
                  onImportFile: _importFile,
                  onExportFormat: _exportFormat,
                  onOpenSettings: _openSettings,
                  onExit: widget.onExit ?? SystemNavigator.pop,
                  onZoomIn: _canvasController.zoomIn,
                  onZoomOut: _canvasController.zoomOut,
                  onFitHoop: _canvasController.fitHoop,
                  onRunBoolean: _runBooleanFromMenu,
                  onSimplifyPath: _runSimplifyFromMenu,
                  onToggleSequencePanel: () => setState(
                    () => _showSequencePanel = !_showSequencePanel,
                  ),
                  onTogglePropertiesPanel: () => setState(
                    () => _showPropertiesPanel = !_showPropertiesPanel,
                  ),
                  onResetWorkspaceLayout: _resetWorkspaceLayout,
                  onShowShortcuts: () => showKeyboardShortcutsDialog(context),
                  onShowAbout: () => showAboutStudioDialog(context),
                  onToggleSnapToGrid: () {
                    final settings = AppSettingsScope.of(context);
                    final next = !settings.snapToGrid;
                    settings.setSnapToGrid(next);
                    _controller.setSnapToGrid(next);
                  },
                  onToggleSnapToPoints: () {
                    final settings = AppSettingsScope.of(context);
                    final next = !settings.snapToPoints;
                    settings.setSnapToPoints(next);
                    _controller.setSnapToPoints(next);
                  },
                  onSelectGridSpacing: (mm) {
                    final settings = AppSettingsScope.of(context);
                    settings.setGridSpacingMm(mm);
                    _controller.setGridSpacingMm(mm);
                  },
                ),

                // 1. Top Menu / Mode Bar (48 px)
                TopMenuBar(
                  controller: _controller,
                  onImportFile: _importFile,
                  onLoadSample: _controller.loadBuiltInSample,
                  onOpenProject: _openProject,
                  onSaveProject: _saveProject,
                  onExportFormat: _exportFormat,
                  onOpenSettings: _openSettings,
                ),

                // 2. Main Docked Workspace
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, wsConstraints) {
                      final rightPanelWidth = wsConstraints.maxWidth < 1100
                          ? (wsConstraints.maxWidth * 0.30).clamp(240.0, 320.0)
                          : 340.0;

                      return Row(
                        children: [
                          // Left Vertical Toolbar (50 px)
                          ToolRail(
                            controller: _controller,
                            onZoomIn: _canvasController.zoomIn,
                            onZoomOut: _canvasController.zoomOut,
                            onFitHoop: _canvasController.fitHoop,
                            onCenterInHoop: _controller.centerInHoop,
                          ),

                          // Center Infinite Millimeter Hoop Canvas + optional Simulator bar
                          Expanded(
                            child: Column(
                              children: [
                                Expanded(
                                  child: StudioCanvas(
                                    controller: _controller,
                                    canvasController: _canvasController,
                                    onImportFile: _importFile,
                                    onLoadSample: _controller.loadBuiltInSample,
                                    onCanvasPointerDown: () {
                                      if (_isTextInputFocused()) {
                                        FocusManager.instance.primaryFocus
                                            ?.unfocus();
                                      }
                                      _shortcutFocusNode.requestFocus();
                                    },
                                  ),
                                ),
                                if (_controller.simulatorVisible)
                                  SimulatorBar(controller: _controller),
                              ],
                            ),
                          ),

                          // Right Split Panel (responsive width, collapsible)
                          if (_showSequencePanel || _showPropertiesPanel)
                            Container(
                              width: rightPanelWidth,
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(color: cs.outlineVariant),
                                ),
                              ),
                              child: !_showPropertiesPanel
                                  ? SequencePanel(controller: _controller)
                                  : !_showSequencePanel
                                      ? InspectorPanel(controller: _controller)
                                      : LayoutBuilder(
                                          builder: (context, rightConstraints) {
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
                                                    controller: _controller,
                                                  ),
                                                ),
                                                MouseRegion(
                                                  cursor: SystemMouseCursors
                                                      .resizeRow,
                                                  child: GestureDetector(
                                                    onVerticalDragUpdate:
                                                        (details) {
                                                      if (totalH <= 0) return;
                                                      setState(() {
                                                        _sequenceFraction = ((topH +
                                                                    details
                                                                        .delta
                                                                        .dy) /
                                                                totalH)
                                                            .clamp(0.22, 0.72);
                                                      });
                                                    },
                                                    child: Container(
                                                      height: 6,
                                                      color: cs.outlineVariant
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
                                                                  .circular(1),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                Expanded(
                                                  child: InspectorPanel(
                                                    controller: _controller,
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                        ),
                            ),
                        ],
                      );
                    },
                  ),
                ),

                // 3. Bottom Status Bar (30 px)
                StatusBar(
                  controller: _controller,
                  canvasController: _canvasController,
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
