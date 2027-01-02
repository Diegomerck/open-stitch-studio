// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../src/rust/api/bridge_api.dart' as rust_api;
import '../src/rust/geom/boolean.dart';
import '../src/rust/open_stitch_bridge.dart';
import '../studio/fabric_presets.dart';
import '../studio/recent_projects.dart';
import '../studio/snap_engine.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import '../studio/workspace_layout.dart';
import 'app_settings.dart';

/// Compact classic desktop MenuBar (`File`, `Edit`, `View`, `Object`, `Stitch`,
/// `Window`, `Help`) rendered above [TopMenuBar].
class DesktopMenuBar extends StatelessWidget {
  const DesktopMenuBar({
    super.key,
    required this.controller,
    required this.showSequencePanel,
    required this.showPropertiesPanel,
    required this.onNewProject,
    required this.onOpenProject,
    required this.onSaveProject,
    required this.onSaveProjectAs,
    required this.onImportFile,
    required this.onExportFormat,
    this.onExportPng,
    this.onExportWorksheet,
    required this.onOpenSettings,
    required this.onExit,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFitHoop,
    required this.onRunBoolean,
    this.onRunPathfinder,
    required this.onSimplifyPath,
    this.onOffsetPath,
    this.onExpandStroke,
    required this.onToggleSequencePanel,
    required this.onTogglePropertiesPanel,
    this.floatingSequence = false,
    this.floatingProperties = false,
    this.onToggleFloatSequence,
    this.onToggleFloatProperties,
    this.workspacePresets = const [],
    this.onApplyWorkspacePreset,
    this.onSaveWorkspacePreset,
    required this.onResetWorkspaceLayout,
    required this.onShowShortcuts,
    required this.onShowAbout,
    required this.onToggleSnapToGrid,
    required this.onToggleSnapToPoints,
    required this.onSelectGridSpacing,
    this.recentProjects = const [],
    this.onOpenRecentProject,
    this.onClearRecentProjects,
  });

  final StudioController controller;
  final bool showSequencePanel;
  final bool showPropertiesPanel;
  final VoidCallback onNewProject;
  final VoidCallback onOpenProject;
  final VoidCallback onSaveProject;
  final VoidCallback onSaveProjectAs;
  final VoidCallback onImportFile;
  final ValueChanged<EmbroideryExportFormat> onExportFormat;
  final VoidCallback? onExportPng;
  final VoidCallback? onExportWorksheet;
  final VoidCallback onOpenSettings;
  final VoidCallback onExit;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFitHoop;
  final ValueChanged<BooleanOpKind> onRunBoolean;
  final ValueChanged<PathfinderOpKind>? onRunPathfinder;
  final VoidCallback onSimplifyPath;
  final VoidCallback? onOffsetPath;
  final VoidCallback? onExpandStroke;
  final VoidCallback onToggleSequencePanel;
  final VoidCallback onTogglePropertiesPanel;
  final bool floatingSequence;
  final bool floatingProperties;
  final VoidCallback? onToggleFloatSequence;
  final VoidCallback? onToggleFloatProperties;
  final List<WorkspaceLayoutPreset> workspacePresets;
  final ValueChanged<WorkspaceLayoutPreset>? onApplyWorkspacePreset;
  final VoidCallback? onSaveWorkspacePreset;
  final VoidCallback onResetWorkspaceLayout;
  final VoidCallback onShowShortcuts;
  final VoidCallback onShowAbout;
  final VoidCallback onToggleSnapToGrid;
  final VoidCallback onToggleSnapToPoints;
  final ValueChanged<double> onSelectGridSpacing;
  final List<RecentProjectEntry> recentProjects;
  final ValueChanged<RecentProjectEntry>? onOpenRecentProject;
  final VoidCallback? onClearRecentProjects;

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final c = controller;

    final busy = c.isBusy;
    final canSave = c.canSaveProject && !busy;
    final canExportStitches = c.canExportStitches && !busy;
    final canExportSvg = c.canExportSvg && !busy;
    final hasSelection = c.selectedObjectIds.isNotEmpty;
    final hasUnlocked = c.hasUnlockedSelection && !busy;
    final canGroup = c.selectedItems.length >= 2 && !busy;
    final canUngroup = c.canUngroupSelection && !busy;
    final canBool = c.canRunBooleanOps && !busy;
    final canAutoroute = c.activeItems.length > 1 && !busy;

    final topButtonStyle = ButtonStyle(
      padding: WidgetStateProperty.all(
        const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
      ),
      minimumSize: WidgetStateProperty.all(const Size(0, 26)),
      maximumSize: WidgetStateProperty.all(const Size(double.infinity, 28)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
      ),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return cs.onSurface.withValues(alpha: 0.38);
        }
        return cs.onSurface;
      }),
    );

    final menuStyle = MenuStyle(
      padding: WidgetStateProperty.all(
        const EdgeInsets.symmetric(vertical: 4),
      ),
      elevation: WidgetStateProperty.all(6),
      backgroundColor: WidgetStateProperty.all(cs.surfaceContainer),
      side: WidgetStateProperty.all(BorderSide(color: cs.outlineVariant)),
    );

    Widget item({
      Key? key,
      required String label,
      String? tooltip,
      String? shortcut,
      IconData? icon,
      bool? checked,
      VoidCallback? onPressed,
    }) {
      final btn = MenuItemButton(
        key: key,
        onPressed: onPressed,
        style: ButtonStyle(
          minimumSize: WidgetStateProperty.all(const Size(210, 30)),
          padding: WidgetStateProperty.all(
            const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        leadingIcon: checked != null
            ? Icon(
                checked ? Icons.check_rounded : Icons.check_box_outline_blank_rounded,
                size: 15,
                color: checked
                    ? cs.primary
                    : cs.onSurfaceVariant.withValues(alpha: 0.45),
              )
            : (icon != null ? Icon(icon, size: 15) : const SizedBox(width: 15)),
        trailingIcon: shortcut != null
            ? Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Text(
                  shortcut,
                  style: TextStyle(
                    fontSize: 11,
                    color: onPressed == null
                        ? cs.onSurface.withValues(alpha: 0.30)
                        : cs.onSurfaceVariant,
                  ),
                ),
              )
            : null,
        child: Text(
          label,
          style: const TextStyle(fontSize: 12),
        ),
      );
      if (tooltip == null || tooltip.isEmpty) return btn;
      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 350),
        preferBelow: false,
        child: btn,
      );
    }

    Widget sub({
      Key? key,
      required String label,
      required List<Widget> children,
      IconData? icon,
      bool enabled = true,
      bool isTopLevel = false,
    }) {
      return SubmenuButton(
        key: key,
        style: isTopLevel
            ? topButtonStyle
            : ButtonStyle(
                minimumSize: WidgetStateProperty.all(const Size(210, 30)),
                padding: WidgetStateProperty.all(
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
        menuStyle: menuStyle,
        leadingIcon: isTopLevel
            ? null
            : (icon != null ? Icon(icon, size: 15) : const SizedBox(width: 15)),
        menuChildren: enabled ? children : const [],
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: enabled ? cs.onSurface : cs.onSurface.withValues(alpha: 0.38),
          ),
        ),
      );
    }

    return Material(
      color: cs.surfaceContainerLow,
      child: Container(
        height: 28,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: MenuBar(
                  style: MenuStyle(
                    backgroundColor: WidgetStateProperty.all(Colors.transparent),
                    elevation: WidgetStateProperty.all(0),
                    padding: WidgetStateProperty.all(
                      const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    shape: WidgetStateProperty.all(
                      const RoundedRectangleBorder(),
                    ),
                  ),
                  children: [
                    // 1. File
                    sub(
                      key: const ValueKey('menu_file'),
                      isTopLevel: true,
                      label: s.menuFile,
                      children: [
                        item(
                          key: const ValueKey('menu_file_new'),
                          label: s.menuNewProject,
                          tooltip: s.menuNewProjectTooltip,
                          shortcut: 'Ctrl+N',
                          icon: Icons.insert_drive_file_outlined,
                          onPressed: busy ? null : onNewProject,
                        ),
                        item(
                          key: const ValueKey('menu_file_open'),
                          label: s.menuOpenProject,
                          tooltip: s.openProjectTooltip,
                          shortcut: 'Ctrl+O',
                          icon: Icons.folder_open_rounded,
                          onPressed: busy ? null : onOpenProject,
                        ),
                        sub(
                          key: const ValueKey('menu_file_open_recent'),
                          label: s.menuOpenRecent,
                          icon: Icons.history_rounded,
                          enabled: !busy,
                          children: recentProjects.isEmpty
                              ? [
                                  item(
                                    key: const ValueKey('menu_recent_empty'),
                                    label: s.menuNoRecentProjects,
                                    onPressed: null,
                                  ),
                                ]
                              : [
                                  for (var idx = 0;
                                      idx < recentProjects.length;
                                      idx++)
                                    Builder(
                                      builder: (_) {
                                        final entry = recentProjects[idx];
                                        final ts = formatCompactTimestamp(
                                          entry.updatedAtIso,
                                        );
                                        final fullTip = entry.filePath ??
                                            entry.autoSaveFilePath ??
                                            entry.title;
                                        return Tooltip(
                                          message: fullTip,
                                          waitDuration: const Duration(
                                            milliseconds: 350,
                                          ),
                                          preferBelow: false,
                                          child: MenuItemButton(
                                            key: ValueKey('menu_recent_$idx'),
                                            onPressed:
                                                onOpenRecentProject == null
                                                    ? null
                                                    : () =>
                                                        onOpenRecentProject!(
                                                          entry,
                                                        ),
                                            style: ButtonStyle(
                                              minimumSize:
                                                  WidgetStateProperty.all(
                                                const Size(280, 30),
                                              ),
                                              padding: WidgetStateProperty.all(
                                                const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 4,
                                                ),
                                              ),
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                            leadingIcon: Icon(
                                              entry.isAutoSave
                                                  ? Icons.autorenew_rounded
                                                  : Icons.description_outlined,
                                              size: 15,
                                              color: entry.isAutoSave
                                                  ? cs.primary
                                                  : cs.onSurfaceVariant,
                                            ),
                                            trailingIcon: Padding(
                                              padding: const EdgeInsets.only(
                                                left: 12,
                                              ),
                                              child: entry.isAutoSave
                                                  ? Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 5,
                                                        vertical: 1.5,
                                                      ),
                                                      decoration: BoxDecoration(
                                                        color:
                                                            cs.primaryContainer,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(4),
                                                      ),
                                                      child: Text(
                                                        '${s.recentAutoSaveBadge} · $ts',
                                                        style: TextStyle(
                                                          fontSize: 9.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: cs
                                                              .onPrimaryContainer,
                                                        ),
                                                      ),
                                                    )
                                                  : Text(
                                                      ts,
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        color:
                                                            cs.onSurfaceVariant,
                                                      ),
                                                    ),
                                            ),
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 200,
                                              ),
                                              child: Text(
                                                entry.title,
                                                style: const TextStyle(
                                                  fontSize: 12,
                                                ),
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  const Divider(height: 6),
                                  item(
                                    key: const ValueKey('menu_recent_clear'),
                                    label: s.menuClearRecent,
                                    tooltip: s.menuClearRecentTooltip,
                                    icon: Icons.clear_all_rounded,
                                    onPressed: onClearRecentProjects,
                                  ),
                                ],
                        ),
                        item(
                          key: const ValueKey('menu_file_save'),
                          label: s.menuSaveProject,
                          tooltip: s.saveProjectTooltip,
                          shortcut: 'Ctrl+S',
                          icon: Icons.save_outlined,
                          onPressed: canSave ? onSaveProject : null,
                        ),
                        item(
                          key: const ValueKey('menu_file_save_as'),
                          label: s.menuSaveProjectAs,
                          tooltip: s.menuSaveProjectAsTooltip,
                          shortcut: 'Ctrl+Shift+S',
                          icon: Icons.save_as_outlined,
                          onPressed: canSave ? onSaveProjectAs : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_file_import'),
                          label: s.menuImportPngSvg,
                          tooltip: s.importPngSvgTooltip,
                          icon: Icons.file_open_outlined,
                          onPressed: busy ? null : onImportFile,
                        ),
                        sub(
                          key: const ValueKey('menu_file_export'),
                          label: s.menuExportSubmenu,
                          icon: Icons.download_rounded,
                          enabled: canExportStitches || canExportSvg,
                          children: [
                            item(
                              key: const ValueKey('menu_export_pes'),
                              label: s.exportFormatPesLabel,
                              tooltip: s.exportFormatPesTooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.pes)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_dst'),
                              label: s.exportFormatDstLabel,
                              tooltip: s.exportFormatDstTooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.dst)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_jef'),
                              label: s.exportFormatJefLabel,
                              tooltip: s.exportFormatJefTooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.jef)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_exp'),
                              label: s.exportFormatExpLabel,
                              tooltip: s.exportFormatExpTooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.exp)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_vp3'),
                              label: s.exportFormatVp3Label,
                              tooltip: s.exportFormatVp3Tooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.vp3)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_xxx'),
                              label: s.exportFormatXxxLabel,
                              tooltip: s.exportFormatXxxTooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.xxx)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_hus'),
                              label: s.exportFormatHusLabel,
                              tooltip: s.exportFormatHusTooltip,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.hus)
                                  : null,
                            ),
                            const Divider(height: 6),
                            item(
                              key: const ValueKey('menu_export_svg'),
                              label: s.exportFormatSvgLabel,
                              tooltip: s.exportFormatSvgTooltip,
                              icon: Icons.polyline_rounded,
                              onPressed: canExportSvg
                                  ? () => onExportFormat(EmbroideryExportFormat.svg)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_png'),
                              label: s.exportFormatPngLabel,
                              tooltip: s.exportFormatPngTooltip,
                              icon: Icons.image_outlined,
                              onPressed: canExportSvg && onExportPng != null
                                  ? onExportPng
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_worksheet'),
                              label: s.exportWorksheetLabel,
                              tooltip: s.exportWorksheetTooltip,
                              icon: Icons.description_outlined,
                              onPressed: (canExportStitches || canExportSvg)
                                  ? onExportWorksheet
                                  : null,
                            ),
                          ],
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_file_settings'),
                          label: s.menuSettings,
                          tooltip: s.menuSettingsTooltip,
                          icon: Icons.settings_outlined,
                          onPressed: onOpenSettings,
                        ),
                        item(
                          key: const ValueKey('menu_file_exit'),
                          label: s.menuExit,
                          tooltip: s.menuExitTooltip,
                          icon: Icons.exit_to_app_rounded,
                          onPressed: onExit,
                        ),
                      ],
                    ),

                    // 2. Edit
                    sub(
                      key: const ValueKey('menu_edit'),
                      isTopLevel: true,
                      label: s.menuEdit,
                      children: [
                        item(
                          key: const ValueKey('menu_edit_undo'),
                          label: s.menuUndo,
                          tooltip: s.undoTooltip,
                          shortcut: 'Ctrl+Z',
                          icon: Icons.undo_rounded,
                          onPressed: c.canUndo ? c.undo : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_redo'),
                          label: s.menuRedo,
                          tooltip: s.redoTooltip,
                          shortcut: 'Ctrl+Shift+Z',
                          icon: Icons.redo_rounded,
                          onPressed: c.canRedo ? c.redo : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_edit_cut'),
                          label: s.menuCut,
                          tooltip: s.menuCutTooltip,
                          shortcut: 'Ctrl+X',
                          icon: Icons.content_cut_rounded,
                          onPressed: hasUnlocked ? c.cutSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_copy'),
                          label: s.menuCopy,
                          tooltip: s.menuCopyTooltip,
                          shortcut: 'Ctrl+C',
                          icon: Icons.content_copy_rounded,
                          onPressed: c.canCopy && !busy
                              ? c.copySelectedObjects
                              : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_paste'),
                          label: s.menuPaste,
                          tooltip: s.menuPasteTooltip,
                          shortcut: 'Ctrl+V',
                          icon: Icons.content_paste_rounded,
                          onPressed: c.canPaste && !busy
                              ? () => c.pasteFromClipboard()
                              : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_paste_in_place'),
                          label: s.menuPasteInPlace,
                          tooltip: s.menuPasteInPlaceTooltip,
                          shortcut: 'Ctrl+Shift+V',
                          icon: Icons.content_paste_go_rounded,
                          onPressed: c.canPaste && !busy
                              ? () => c.pasteFromClipboard(inPlace: true)
                              : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_edit_duplicate'),
                          label: s.menuDuplicate,
                          tooltip: s.menuDuplicateTooltip,
                          shortcut: 'Ctrl+D',
                          icon: Icons.copy_all_rounded,
                          onPressed: hasUnlocked ? c.duplicateSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_select_all'),
                          label: s.menuSelectAll,
                          tooltip: s.menuSelectAllTooltip,
                          shortcut: 'Ctrl+A',
                          icon: Icons.select_all_rounded,
                          onPressed: c.activeItems.isNotEmpty
                              ? c.selectAllActiveObjects
                              : null,
                        ),
                        sub(
                          key: const ValueKey('menu_edit_select_same'),
                          label: s.menuSelectSameSubmenu,
                          icon: Icons.filter_list_rounded,
                          enabled: hasSelection && !busy,
                          children: [
                            item(
                              key: const ValueKey('menu_select_same_color'),
                              label: s.menuSelectSameColor,
                              tooltip: s.menuSelectSameColorTooltip,
                              icon: Icons.palette_outlined,
                              onPressed: hasSelection ? c.selectSameColor : null,
                            ),
                            item(
                              key: const ValueKey('menu_select_same_stitch_type'),
                              label: s.menuSelectSameStitchType,
                              tooltip: s.menuSelectSameStitchTypeTooltip,
                              icon: Icons.gesture_rounded,
                              onPressed: hasSelection
                                  ? c.selectSameStitchType
                                  : null,
                            ),
                          ],
                        ),
                        item(
                          key: const ValueKey('menu_edit_delete'),
                          label: s.menuDelete,
                          tooltip: s.menuDeleteTooltip,
                          shortcut: 'Del',
                          icon: Icons.delete_outline_rounded,
                          onPressed:
                              hasUnlocked ? c.excludeSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_clear_selection'),
                          label: s.menuClearSelection,
                          tooltip: s.menuClearSelectionTooltip,
                          shortcut: 'Esc',
                          icon: Icons.deselect_rounded,
                          onPressed: hasSelection ? c.clearSelection : null,
                        ),
                      ],
                    ),

                    // 3. View
                    sub(
                      key: const ValueKey('menu_view'),
                      isTopLevel: true,
                      label: s.menuView,
                      children: [
                        item(
                          key: const ValueKey('menu_view_zoom_in'),
                          label: s.menuZoomIn,
                          tooltip: s.menuZoomInTooltip,
                          shortcut: 'Ctrl++',
                          icon: Icons.zoom_in_rounded,
                          onPressed: onZoomIn,
                        ),
                        item(
                          key: const ValueKey('menu_view_zoom_out'),
                          label: s.menuZoomOut,
                          tooltip: s.menuZoomOutTooltip,
                          shortcut: 'Ctrl+-',
                          icon: Icons.zoom_out_rounded,
                          onPressed: onZoomOut,
                        ),
                        item(
                          key: const ValueKey('menu_view_fit_hoop'),
                          label: s.menuFitHoop,
                          tooltip: s.zoomResetTooltip,
                          shortcut: 'Ctrl+0',
                          icon: Icons.fit_screen_rounded,
                          onPressed: onFitHoop,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_view_grid'),
                          label: s.menuToggleGrid,
                          tooltip: s.menuToggleGridTooltip,
                          checked: c.showGrid,
                          onPressed: c.toggleGrid,
                        ),
                        item(
                          key: const ValueKey('menu_view_rulers'),
                          label: s.menuToggleRulers,
                          tooltip: s.menuToggleRulersTooltip,
                          checked: c.showRulers,
                          onPressed: c.toggleRulers,
                        ),
                        item(
                          key: const ValueKey('menu_view_true_view'),
                          label: s.menuToggleTrueView,
                          tooltip: s.trueViewTooltip,
                          checked: c.trueView,
                          onPressed: c.toggleTrueView,
                        ),
                        item(
                          key: const ValueKey('menu_view_needle_drops'),
                          label: s.menuToggleNeedleDrops,
                          tooltip: s.menuToggleNeedleDropsTooltip,
                          checked: c.showNeedleDrops,
                          onPressed: c.toggleNeedleDrops,
                        ),
                        item(
                          key: const ValueKey('menu_view_jumps'),
                          label: s.menuToggleJumps,
                          tooltip: s.menuToggleJumpsTooltip,
                          checked: c.showJumps,
                          onPressed: c.toggleJumps,
                        ),
                        item(
                          key: const ValueKey('menu_view_vectors'),
                          label: s.menuToggleVectors,
                          tooltip: s.vectorsTooltip,
                          checked: c.showVectors,
                          onPressed: c.toggleVectors,
                        ),
                        item(
                          key: const ValueKey('menu_view_simulator'),
                          label: s.menuToggleSimulator,
                          tooltip: s.simulatorTooltip,
                          checked: c.simulatorVisible,
                          onPressed: c.toggleSimulator,
                        ),
                        item(
                          key: const ValueKey('menu_view_wireframe'),
                          label: s.menuWireframeMode,
                          tooltip: s.menuWireframeModeTooltip,
                          shortcut: 'Ctrl+Y',
                          checked: c.wireframeMode,
                          onPressed: c.toggleWireframeMode,
                        ),
                        item(
                          key: const ValueKey('menu_view_minimap'),
                          label: s.menuNavigatorMinimap,
                          tooltip: s.menuNavigatorMinimapTooltip,
                          checked: c.showNavigatorMinimap,
                          onPressed: c.toggleNavigatorMinimap,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_view_snap_grid'),
                          label: s.menuSnapToGrid,
                          tooltip: s.snapGridTooltip,
                          checked: c.snapToGrid,
                          onPressed: onToggleSnapToGrid,
                        ),
                        item(
                          key: const ValueKey('menu_view_snap_points'),
                          label: s.menuSnapToPoints,
                          tooltip: s.snapPointsTooltip,
                          checked: c.snapToPoints,
                          onPressed: onToggleSnapToPoints,
                        ),
                        item(
                          key: const ValueKey('menu_view_snap_segments'),
                          label: s.menuSnapToSegments,
                          tooltip: s.menuSnapToSegmentsTooltip,
                          checked: c.snapToSegments,
                          onPressed: c.toggleSnapToSegments,
                        ),
                        item(
                          key: const ValueKey('menu_view_smart_guides'),
                          label: s.menuSmartGuides,
                          tooltip: s.menuSmartGuidesTooltip,
                          checked: c.smartGuidesEnabled,
                          onPressed: c.toggleSmartGuides,
                        ),
                        item(
                          key: const ValueKey('menu_view_add_guide_h'),
                          label: s.menuAddGuideH,
                          icon: Icons.horizontal_rule_rounded,
                          onPressed: () => c.addRulerGuide(
                            isHorizontal: true,
                            coordHoopMm: 0.0,
                          ),
                        ),
                        item(
                          key: const ValueKey('menu_view_add_guide_v'),
                          label: s.menuAddGuideV,
                          icon: Icons.vertical_align_center_rounded,
                          onPressed: () => c.addRulerGuide(
                            isHorizontal: false,
                            coordHoopMm: 0.0,
                          ),
                        ),
                        item(
                          key: const ValueKey('menu_view_lock_guides'),
                          label: s.menuLockGuides,
                          checked: c.guidesLocked,
                          onPressed: c.toggleGuidesLocked,
                        ),
                        item(
                          key: const ValueKey('menu_view_clear_guides'),
                          label: s.menuClearGuides,
                          icon: Icons.clear_all_rounded,
                          onPressed: c.guides.isNotEmpty
                              ? c.clearRulerGuides
                              : null,
                        ),
                        sub(
                          key: const ValueKey('menu_view_grid_spacing'),
                          label: s.menuGridSpacing,
                          icon: Icons.grid_on_rounded,
                          children: [
                            item(
                              key: const ValueKey('menu_grid_spacing_off'),
                              label: s.gridSpacingOffMenuLabel,
                              tooltip: s.gridSpacingOffTooltip,
                              checked: !c.snapToGrid,
                              onPressed: () =>
                                  onSelectGridSpacing(gridSpacingOffValue),
                            ),
                            const Divider(height: 6),
                            for (final mm in supportedGridSpacingsMm)
                              item(
                                key: ValueKey('menu_grid_spacing_${mm.toInt()}'),
                                label: '${mm.toInt()} mm',
                                tooltip: s.gridSpacingTooltip(mm),
                                checked: c.snapToGrid &&
                                    (c.gridSpacingMm - mm).abs() < 1e-4,
                                onPressed: () => onSelectGridSpacing(mm),
                              ),
                          ],
                        ),
                      ],
                    ),

                    // 4. Object / Path
                    sub(
                      key: const ValueKey('menu_object'),
                      isTopLevel: true,
                      label: s.menuObject,
                      children: [
                        item(
                          key: const ValueKey('menu_object_group'),
                          label: s.menuGroup,
                          tooltip: s.menuGroupTooltip,
                          shortcut: 'Ctrl+G',
                          icon: Icons.group_work_outlined,
                          onPressed: canGroup ? c.groupSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_object_ungroup'),
                          label: s.menuUngroup,
                          tooltip: s.menuUngroupTooltip,
                          shortcut: 'Ctrl+Shift+G',
                          icon: Icons.link_off_rounded,
                          onPressed: canUngroup ? c.ungroupSelectedObjects : null,
                        ),
                        const Divider(height: 6),
                        sub(
                          key: const ValueKey('menu_object_arrange'),
                          label: s.menuArrangeSubmenu,
                          icon: Icons.layers_outlined,
                          enabled: hasSelection && c.activeItems.length > 1 && !busy,
                          children: [
                            item(
                              key: const ValueKey('menu_arrange_front'),
                              label: s.menuBringToFront,
                              tooltip: s.menuBringToFrontTooltip,
                              shortcut: 'Ctrl+Shift+]',
                              icon: Icons.flip_to_front_rounded,
                              onPressed: () => c.arrangeSelectedObjects(
                                ZOrderAction.bringToFront,
                              ),
                            ),
                            item(
                              key: const ValueKey('menu_arrange_forward'),
                              label: s.menuBringForward,
                              tooltip: s.menuBringForwardTooltip,
                              shortcut: 'Ctrl+]',
                              icon: Icons.arrow_upward_rounded,
                              onPressed: () => c.arrangeSelectedObjects(
                                ZOrderAction.bringForward,
                              ),
                            ),
                            item(
                              key: const ValueKey('menu_arrange_backward'),
                              label: s.menuSendBackward,
                              tooltip: s.menuSendBackwardTooltip,
                              shortcut: 'Ctrl+[',
                              icon: Icons.arrow_downward_rounded,
                              onPressed: () => c.arrangeSelectedObjects(
                                ZOrderAction.sendBackward,
                              ),
                            ),
                            item(
                              key: const ValueKey('menu_arrange_back'),
                              label: s.menuSendToBack,
                              tooltip: s.menuSendToBackTooltip,
                              shortcut: 'Ctrl+Shift+[',
                              icon: Icons.flip_to_back_rounded,
                              onPressed: () => c.arrangeSelectedObjects(
                                ZOrderAction.sendToBack,
                              ),
                            ),
                          ],
                        ),
                        item(
                          key: const ValueKey('menu_object_flip_h'),
                          label: s.menuFlipH,
                          tooltip: s.flipHorizontalTooltip,
                          icon: Icons.flip_rounded,
                          onPressed: hasUnlocked
                              ? () => c.flipSelectedObjects(horizontal: true)
                              : null,
                        ),
                        item(
                          key: const ValueKey('menu_object_flip_v'),
                          label: s.menuFlipV,
                          tooltip: s.flipVerticalTooltip,
                          icon: Icons.flip_camera_android_rounded,
                          onPressed: hasUnlocked
                              ? () => c.flipSelectedObjects(horizontal: false)
                              : null,
                        ),
                        sub(
                          key: const ValueKey('menu_object_align'),
                          label: s.menuAlignSubmenu,
                          icon: Icons.align_horizontal_left_rounded,
                          enabled: hasUnlocked,
                          children: [
                            item(
                              label: s.menuAlignLeft,
                              tooltip: s.alignLeftTooltip,
                              icon: Icons.align_horizontal_left_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.left),
                            ),
                            item(
                              label: s.menuAlignCenterH,
                              tooltip: s.alignCenterHTooltip,
                              icon: Icons.align_horizontal_center_rounded,
                              onPressed: () => c.alignSelectedObjects(
                                VectorAlignment.centerHorizontal,
                              ),
                            ),
                            item(
                              label: s.menuAlignRight,
                              tooltip: s.alignRightTooltip,
                              icon: Icons.align_horizontal_right_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.right),
                            ),
                            const Divider(height: 6),
                            item(
                              label: s.menuAlignTop,
                              tooltip: s.alignTopTooltip,
                              icon: Icons.align_vertical_top_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.top),
                            ),
                            item(
                              label: s.menuAlignMiddleV,
                              tooltip: s.alignCenterVTooltip,
                              icon: Icons.align_vertical_center_rounded,
                              onPressed: () => c.alignSelectedObjects(
                                VectorAlignment.centerVertical,
                              ),
                            ),
                            item(
                              label: s.menuAlignBottom,
                              tooltip: s.alignBottomTooltip,
                              icon: Icons.align_vertical_bottom_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.bottom),
                            ),
                          ],
                        ),
                        sub(
                          key: const ValueKey('menu_object_distribute'),
                          label: s.menuDistributeSubmenu,
                          icon: Icons.view_column_outlined,
                          enabled: c.canDistributeSelection && !busy,
                          children: [
                            item(
                              key: const ValueKey('menu_distribute_h_centers'),
                              label: s.distributeHCenters,
                              tooltip: s.distributeHCentersTooltip,
                              onPressed: () => c.distributeSelectedObjects(
                                VectorDistribution.horizontalCenters,
                              ),
                            ),
                            item(
                              key: const ValueKey('menu_distribute_h_spacing'),
                              label: s.distributeHSpacing,
                              tooltip: s.distributeHSpacingTooltip,
                              onPressed: () => c.distributeSelectedObjects(
                                VectorDistribution.horizontalSpacing,
                              ),
                            ),
                            item(
                              key: const ValueKey('menu_distribute_v_centers'),
                              label: s.distributeVCenters,
                              tooltip: s.distributeVCentersTooltip,
                              onPressed: () => c.distributeSelectedObjects(
                                VectorDistribution.verticalCenters,
                              ),
                            ),
                            item(
                              key: const ValueKey('menu_distribute_v_spacing'),
                              label: s.distributeVSpacing,
                              tooltip: s.distributeVSpacingTooltip,
                              onPressed: () => c.distributeSelectedObjects(
                                VectorDistribution.verticalSpacing,
                              ),
                            ),
                          ],
                        ),
                        item(
                          key: const ValueKey('menu_object_transform_again'),
                          label: s.menuTransformAgain,
                          tooltip: s.menuTransformAgainTooltip,
                          shortcut: 'Ctrl+Alt+D',
                          icon: Icons.repeat_rounded,
                          onPressed: c.canTransformAgain && !busy
                              ? c.transformAgain
                              : null,
                        ),
                        const Divider(height: 6),
                        sub(
                          key: const ValueKey('menu_object_booleans'),
                          label: s.menuBooleanOpsSubmenu,
                          icon: Icons.join_full_rounded,
                          enabled: canBool,
                          children: [
                            item(
                              key: const ValueKey('menu_bool_union'),
                              label: s.booleanUnion,
                              tooltip: s.booleanUnionTooltip,
                              icon: Icons.join_full_rounded,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.union)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_bool_subtract'),
                              label: s.booleanSubtract,
                              tooltip: s.booleanSubtractTooltip,
                              icon: Icons.join_left_rounded,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.difference)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_bool_intersect'),
                              label: s.booleanIntersect,
                              tooltip: s.booleanIntersectTooltip,
                              icon: Icons.join_inner_rounded,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.intersect)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_bool_exclude'),
                              label: s.booleanExclude,
                              tooltip: s.booleanExcludeTooltip,
                              icon: Icons.difference_outlined,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.exclude)
                                  : null,
                            ),
                            const Divider(height: 6),
                            item(
                              key: const ValueKey('menu_pathfinder_divide'),
                              label: s.pathfinderDivide,
                              tooltip: s.pathfinderDivideTooltip,
                              icon: Icons.grid_view_rounded,
                              onPressed: canBool && onRunPathfinder != null
                                  ? () =>
                                      onRunPathfinder!(PathfinderOpKind.divide)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_pathfinder_trim'),
                              label: s.pathfinderTrim,
                              tooltip: s.pathfinderTrimTooltip,
                              icon: Icons.layers_clear_outlined,
                              onPressed: canBool && onRunPathfinder != null
                                  ? () =>
                                      onRunPathfinder!(PathfinderOpKind.trim)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_pathfinder_merge'),
                              label: s.pathfinderMerge,
                              tooltip: s.pathfinderMergeTooltip,
                              icon: Icons.merge_type_rounded,
                              onPressed: canBool && onRunPathfinder != null
                                  ? () =>
                                      onRunPathfinder!(PathfinderOpKind.merge)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_pathfinder_crop'),
                              label: s.pathfinderCrop,
                              tooltip: s.pathfinderCropTooltip,
                              icon: Icons.crop_rounded,
                              onPressed: canBool && onRunPathfinder != null
                                  ? () =>
                                      onRunPathfinder!(PathfinderOpKind.crop)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_pathfinder_outline'),
                              label: s.pathfinderOutline,
                              tooltip: s.pathfinderOutlineTooltip,
                              icon: Icons.border_style_rounded,
                              onPressed: hasUnlocked && onRunPathfinder != null
                                  ? () =>
                                      onRunPathfinder!(PathfinderOpKind.outline)
                                  : null,
                            ),
                            const Divider(height: 6),
                            item(
                              key: const ValueKey('menu_make_compound_path'),
                              label: s.makeCompoundPath,
                              icon: Icons.layers_rounded,
                              onPressed: c.canMakeCompoundPath && !busy
                                  ? c.makeCompoundPath
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_release_compound_path'),
                              label: s.releaseCompoundPath,
                              icon: Icons.layers_clear_rounded,
                              onPressed: c.canReleaseCompoundPath && !busy
                                  ? c.releaseCompoundPath
                                  : null,
                            ),
                          ],
                        ),
                        item(
                          key: const ValueKey('menu_object_simplify'),
                          label: s.menuSimplifyPath,
                          tooltip: s.menuSimplifyPathTooltip,
                          icon: Icons.auto_fix_normal_rounded,
                          onPressed: hasUnlocked ? onSimplifyPath : null,
                        ),
                        item(
                          key: const ValueKey('menu_object_offset_path'),
                          label: s.menuOffsetPath,
                          tooltip: s.menuOffsetPathTooltip,
                          icon: Icons.open_in_full_rounded,
                          onPressed: c.canOffsetSelection && !busy
                              ? onOffsetPath
                              : null,
                        ),
                        item(
                          key: const ValueKey('menu_object_expand_stroke'),
                          label: s.menuExpandStroke,
                          tooltip: s.menuExpandStrokeTooltip,
                          icon: Icons.border_outer_rounded,
                          onPressed: c.canExpandStrokeSelection && !busy
                              ? onExpandStroke
                              : null,
                        ),
                      ],
                    ),

                    // 5. Stitch
                    sub(
                      key: const ValueKey('menu_stitch'),
                      isTopLevel: true,
                      label: s.menuStitch,
                      children: [
                        item(
                          key: const ValueKey('menu_stitch_autoroute'),
                          label: s.menuAutoroute,
                          tooltip: s.autorouteTooltip,
                          icon: Icons.auto_fix_high_rounded,
                          onPressed: canAutoroute ? c.autorouteSequence : null,
                        ),
                        item(
                          key: const ValueKey('menu_stitch_auto_satin'),
                          label: s.menuConvertToSatin,
                          tooltip: s.convertToSatinTooltip,
                          icon: Icons.line_weight_rounded,
                          onPressed:
                              hasUnlocked ? c.convertSelectedToSatinColumn : null,
                        ),
                        item(
                          key: const ValueKey('menu_stitch_spread_angles'),
                          label: s.menuSpreadAngles,
                          tooltip: s.spreadAnglesTooltip,
                          icon: Icons.sync_alt_rounded,
                          onPressed: c.selectedItems.length >= 2 && !busy
                              ? c.spreadSelectedAngles
                              : null,
                        ),
                        sub(
                          key: const ValueKey('menu_stitch_fabric_presets'),
                          label: s.menuFabricPresetsSubmenu,
                          icon: Icons.texture_rounded,
                          enabled: c.activeItems.isNotEmpty && !busy,
                          children: [
                            for (final preset in FabricPresets.all)
                              item(
                                key: ValueKey(
                                  'menu_fabric_preset_${preset.id.name}',
                                ),
                                label: s.fabricPresetLabel(preset.id.name),
                                tooltip: s.fabricPresetTooltip(preset.id.name),
                                checked:
                                    c.activeFabricPresetId == preset.id,
                                onPressed: () => c.applyFabricPreset(
                                  preset.id,
                                  selectedOnly:
                                      c.selectedObjectIds.isNotEmpty,
                                ),
                              ),
                          ],
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_stitch_mode_vector'),
                          label: s.menuSwitchVectorMode,
                          tooltip: s.workspaceModeVectorTooltip,
                          checked: c.workspaceMode == StudioWorkspaceMode.vector,
                          onPressed: () =>
                              c.setWorkspaceMode(StudioWorkspaceMode.vector),
                        ),
                        item(
                          key: const ValueKey('menu_stitch_mode_stitch'),
                          label: s.menuSwitchStitchMode,
                          tooltip: s.workspaceModeStitchTooltip,
                          checked: c.workspaceMode == StudioWorkspaceMode.stitch,
                          onPressed: () =>
                              c.setWorkspaceMode(StudioWorkspaceMode.stitch),
                        ),
                        const Divider(height: 6),
                        sub(
                          key: const ValueKey('menu_stitch_angles'),
                          label: s.menuQuickAnglesSubmenu,
                          icon: Icons.rotate_right_rounded,
                          enabled: hasUnlocked,
                          children: [
                            for (final deg in const [0, 45, 90, 135])
                              item(
                                key: ValueKey('menu_stitch_angle_$deg'),
                                label: '$deg°',
                                tooltip: s.anglePresetTooltip(deg),
                                onPressed: hasUnlocked
                                    ? () => c.batchUpdateSelectedAngle(
                                          deg.toDouble(),
                                          immediate: true,
                                        )
                                    : null,
                              ),
                          ],
                        ),
                      ],
                    ),

                    // 6. Window
                    sub(
                      key: const ValueKey('menu_window'),
                      isTopLevel: true,
                      label: s.menuWindow,
                      children: [
                        item(
                          key: const ValueKey('menu_window_sequence'),
                          label: s.menuSequencePanel,
                          tooltip: s.menuSequencePanelTooltip,
                          checked: showSequencePanel,
                          onPressed: onToggleSequencePanel,
                        ),
                        item(
                          key: const ValueKey('menu_window_properties'),
                          label: s.menuPropertiesPanel,
                          tooltip: s.menuPropertiesPanelTooltip,
                          checked: showPropertiesPanel,
                          onPressed: onTogglePropertiesPanel,
                        ),
                        if (onToggleFloatSequence != null)
                          item(
                            key: const ValueKey('menu_window_float_sequence'),
                            label: s.menuFloatSequence,
                            checked: floatingSequence,
                            onPressed: onToggleFloatSequence,
                          ),
                        if (onToggleFloatProperties != null)
                          item(
                            key: const ValueKey('menu_window_float_properties'),
                            label: s.menuFloatProperties,
                            checked: floatingProperties,
                            onPressed: onToggleFloatProperties,
                          ),
                        if (workspacePresets.isNotEmpty) ...[
                          const Divider(height: 6),
                          sub(
                            key: const ValueKey('menu_window_presets'),
                            label: s.menuWorkspacePresets,
                            icon: Icons.workspaces_outlined,
                            children: [
                              for (final p in workspacePresets)
                                item(
                                  key: ValueKey('menu_ws_preset_${p.id}'),
                                  label: s.workspacePresetLabel(p.id, p.name),
                                  onPressed: onApplyWorkspacePreset == null
                                      ? null
                                      : () => onApplyWorkspacePreset!(p),
                                ),
                              if (onSaveWorkspacePreset != null) ...[
                                const Divider(height: 6),
                                item(
                                  key: const ValueKey('menu_ws_save_preset'),
                                  label: s.menuSaveWorkspacePreset,
                                  icon: Icons.save_outlined,
                                  onPressed: onSaveWorkspacePreset,
                                ),
                              ],
                            ],
                          ),
                        ],
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_window_reset_layout'),
                          label: s.menuResetLayout,
                          tooltip: s.menuResetLayoutTooltip,
                          icon: Icons.dashboard_customize_outlined,
                          onPressed: onResetWorkspaceLayout,
                        ),
                      ],
                    ),

                    // 7. Help
                    sub(
                      key: const ValueKey('menu_help'),
                      isTopLevel: true,
                      label: s.menuHelp,
                      children: [
                        item(
                          key: const ValueKey('menu_help_shortcuts'),
                          label: s.menuKeyboardShortcuts,
                          tooltip: s.menuKeyboardShortcutsTooltip,
                          icon: Icons.keyboard_outlined,
                          onPressed: onShowShortcuts,
                        ),
                        item(
                          key: const ValueKey('menu_help_about'),
                          label: s.menuAbout,
                          tooltip: s.menuAboutTooltip,
                          icon: Icons.info_outline_rounded,
                          onPressed: onShowAbout,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Shows the bilingual Keyboard Shortcuts modal dialog.
Future<void> showKeyboardShortcutsDialog(BuildContext context) {
  final s = AppSettingsScope.stringsOf(context);
  final cs = Theme.of(context).colorScheme;

  Widget section(String title, List<(String, String)> entries) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
          ),
          const SizedBox(height: 4),
          for (final (keys, desc) in entries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  SizedBox(
                    width: 118,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Text(
                        keys,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      desc,
                      style: TextStyle(fontSize: 12, color: cs.onSurface),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.shortcutsDialogTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 500),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              section(s.shortcutsCatFileEdit, [
                ('Ctrl+N', s.menuNewProject),
                ('Ctrl+W', s.closeTabTooltip),
                ('Ctrl+O', s.menuOpenProject),
                ('Ctrl+S', s.menuSaveProject),
                ('Ctrl+Shift+S', s.menuSaveProjectAs),
                ('Ctrl+Z', s.menuUndo),
                ('Ctrl+Shift+Z', s.menuRedo),
                ('Ctrl+X', s.menuCut),
                ('Ctrl+C', s.menuCopy),
                ('Ctrl+V', s.menuPaste),
                ('Ctrl+Shift+V', s.menuPasteInPlace),
                ('Ctrl+D', s.menuDuplicate),
                ('Ctrl+Alt+D', s.menuTransformAgain),
                ('Ctrl+Shift+]', s.menuBringToFront),
                ('Ctrl+]', s.menuBringForward),
                ('Ctrl+[', s.menuSendBackward),
                ('Ctrl+Shift+[', s.menuSendToBack),
                ('Ctrl+A', s.menuSelectAll),
                ('Ctrl+G', s.menuGroup),
                ('Ctrl+Shift+G', s.menuUngroup),
                ('Del / Backspace', s.menuDelete),
                ('Esc', s.menuClearSelection),
              ]),
              section(s.shortcutsCatView, [
                ('Ctrl++', s.menuZoomIn),
                ('Ctrl+-', s.menuZoomOut),
                ('Ctrl+0', s.menuFitHoop),
                ('H', s.toolPan),
                ('Space', s.simulatorPlayTooltip),
              ]),
              section(s.shortcutsCatVectorTools, [
                ('V', s.toolSelect),
                ('B', s.isEs ? 'Pluma / Bézier (B)' : 'Pen / Bézier (B)'),
                ('D', s.toolPencil),
                ('T', s.toolText),
                ('I', s.toolEyedropper),
                ('M', s.isEs ? 'Selección por área (M)' : 'Box Select (M)'),
                ('E', s.toolEraser),
                ('X', s.toolPathEraser),
                ('K', s.toolKnife),
                ('U', s.isEs ? 'Rectángulo (U)' : 'Rectangle (U)'),
                ('O', s.isEs ? 'Elipse / Círculo (O)' : 'Ellipse / Circle (O)'),
                ('P', s.isEs ? 'Polígono / Estrella (P)' : 'Polygon / Star (P)'),
                ('L', s.toolLine),
              ]),
              section(s.shortcutsCatStitchTools, [
                ('R', s.toolRunning),
                ('S', s.toolSatin),
                ('F', s.toolTatami),
              ]),
              section(s.shortcutsCatNodeEdit, [
                ('N', s.toolNodeEdit),
                ('Ctrl+J', s.nodeJoinAction),
                ('Enter', s.finishDrawing),
                ('Backspace', s.isEs ? 'Quitar último punto' : 'Remove last anchor'),
                ('Del', s.deleteNode),
              ]),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(s.closeButton),
        ),
      ],
    ),
  );
}

/// Shows the About Open Stitch Studio modal dialog with version `v0.8.0` and
/// live Rust core status.
Future<void> showAboutStudioDialog(BuildContext context) {
  final s = AppSettingsScope.stringsOf(context);
  final cs = Theme.of(context).colorScheme;

  String rustStatus = s.aboutRustCoreStandby;
  if (OpenStitchBridge.isInitialized) {
    try {
      rustStatus = s.aboutRustCoreActive(rust_api.openStitchCoreVersion());
    } catch (_) {
      rustStatus = s.aboutRustCoreStandby;
    }
  }

  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.auto_awesome_mosaic_rounded, color: cs.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(s.studioTitle)),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                s.aboutVersionLabel,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: cs.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(s.aboutSubtitle, style: TextStyle(fontSize: 13, color: cs.onSurface)),
            const SizedBox(height: 12),
            Row(
              children: [
                Icon(Icons.memory_rounded, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${s.aboutRustCoreLabel}: $rustStatus',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(Icons.verified_user_outlined, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Text(
                  s.aboutLicenseLabel,
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(s.closeButton),
        ),
      ],
    ),
  );
}
