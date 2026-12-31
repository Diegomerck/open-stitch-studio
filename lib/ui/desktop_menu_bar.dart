// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../src/rust/api/bridge_api.dart' as rust_api;
import '../src/rust/geom/boolean.dart';
import '../src/rust/open_stitch_bridge.dart';
import '../studio/snap_engine.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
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
    required this.onOpenSettings,
    required this.onExit,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFitHoop,
    required this.onRunBoolean,
    required this.onSimplifyPath,
    required this.onToggleSequencePanel,
    required this.onTogglePropertiesPanel,
    required this.onResetWorkspaceLayout,
    required this.onShowShortcuts,
    required this.onShowAbout,
    required this.onToggleSnapToGrid,
    required this.onToggleSnapToPoints,
    required this.onSelectGridSpacing,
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
  final VoidCallback onOpenSettings;
  final VoidCallback onExit;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFitHoop;
  final ValueChanged<BooleanOpKind> onRunBoolean;
  final VoidCallback onSimplifyPath;
  final VoidCallback onToggleSequencePanel;
  final VoidCallback onTogglePropertiesPanel;
  final VoidCallback onResetWorkspaceLayout;
  final VoidCallback onShowShortcuts;
  final VoidCallback onShowAbout;
  final VoidCallback onToggleSnapToGrid;
  final VoidCallback onToggleSnapToPoints;
  final ValueChanged<double> onSelectGridSpacing;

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
      String? shortcut,
      IconData? icon,
      bool? checked,
      VoidCallback? onPressed,
    }) {
      return MenuItemButton(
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
                          icon: Icons.insert_drive_file_outlined,
                          onPressed: busy ? null : onNewProject,
                        ),
                        item(
                          key: const ValueKey('menu_file_open'),
                          label: s.menuOpenProject,
                          shortcut: 'Ctrl+O',
                          icon: Icons.folder_open_rounded,
                          onPressed: busy ? null : onOpenProject,
                        ),
                        item(
                          key: const ValueKey('menu_file_save'),
                          label: s.menuSaveProject,
                          shortcut: 'Ctrl+S',
                          icon: Icons.save_outlined,
                          onPressed: canSave ? onSaveProject : null,
                        ),
                        item(
                          key: const ValueKey('menu_file_save_as'),
                          label: s.menuSaveProjectAs,
                          shortcut: 'Ctrl+Shift+S',
                          icon: Icons.save_as_outlined,
                          onPressed: canSave ? onSaveProjectAs : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_file_import'),
                          label: s.menuImportPngSvg,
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
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.pes)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_dst'),
                              label: s.exportFormatDstLabel,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.dst)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_export_jef'),
                              label: s.exportFormatJefLabel,
                              icon: Icons.download_rounded,
                              onPressed: canExportStitches
                                  ? () => onExportFormat(EmbroideryExportFormat.jef)
                                  : null,
                            ),
                            const Divider(height: 6),
                            item(
                              key: const ValueKey('menu_export_svg'),
                              label: s.exportFormatSvgLabel,
                              icon: Icons.polyline_rounded,
                              onPressed: canExportSvg
                                  ? () => onExportFormat(EmbroideryExportFormat.svg)
                                  : null,
                            ),
                          ],
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_file_settings'),
                          label: s.menuSettings,
                          icon: Icons.settings_outlined,
                          onPressed: onOpenSettings,
                        ),
                        item(
                          key: const ValueKey('menu_file_exit'),
                          label: s.menuExit,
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
                          shortcut: 'Ctrl+Z',
                          icon: Icons.undo_rounded,
                          onPressed: c.canUndo ? c.undo : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_redo'),
                          label: s.menuRedo,
                          shortcut: 'Ctrl+Shift+Z',
                          icon: Icons.redo_rounded,
                          onPressed: c.canRedo ? c.redo : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_edit_duplicate'),
                          label: s.menuDuplicate,
                          shortcut: 'Ctrl+D',
                          icon: Icons.copy_all_rounded,
                          onPressed: hasUnlocked ? c.duplicateSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_select_all'),
                          label: s.menuSelectAll,
                          shortcut: 'Ctrl+A',
                          icon: Icons.select_all_rounded,
                          onPressed: c.activeItems.isNotEmpty
                              ? c.selectAllActiveObjects
                              : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_delete'),
                          label: s.menuDelete,
                          shortcut: 'Del',
                          icon: Icons.delete_outline_rounded,
                          onPressed:
                              hasUnlocked ? c.excludeSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_edit_clear_selection'),
                          label: s.menuClearSelection,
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
                          shortcut: 'Ctrl++',
                          icon: Icons.zoom_in_rounded,
                          onPressed: onZoomIn,
                        ),
                        item(
                          key: const ValueKey('menu_view_zoom_out'),
                          label: s.menuZoomOut,
                          shortcut: 'Ctrl+-',
                          icon: Icons.zoom_out_rounded,
                          onPressed: onZoomOut,
                        ),
                        item(
                          key: const ValueKey('menu_view_fit_hoop'),
                          label: s.menuFitHoop,
                          shortcut: 'Ctrl+0',
                          icon: Icons.fit_screen_rounded,
                          onPressed: onFitHoop,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_view_grid'),
                          label: s.menuToggleGrid,
                          checked: c.showGrid,
                          onPressed: c.toggleGrid,
                        ),
                        item(
                          key: const ValueKey('menu_view_rulers'),
                          label: s.menuToggleRulers,
                          checked: c.showRulers,
                          onPressed: c.toggleRulers,
                        ),
                        item(
                          key: const ValueKey('menu_view_true_view'),
                          label: s.menuToggleTrueView,
                          checked: c.trueView,
                          onPressed: c.toggleTrueView,
                        ),
                        item(
                          key: const ValueKey('menu_view_needle_drops'),
                          label: s.menuToggleNeedleDrops,
                          checked: c.showNeedleDrops,
                          onPressed: c.toggleNeedleDrops,
                        ),
                        item(
                          key: const ValueKey('menu_view_jumps'),
                          label: s.menuToggleJumps,
                          checked: c.showJumps,
                          onPressed: c.toggleJumps,
                        ),
                        item(
                          key: const ValueKey('menu_view_vectors'),
                          label: s.menuToggleVectors,
                          checked: c.showVectors,
                          onPressed: c.toggleVectors,
                        ),
                        item(
                          key: const ValueKey('menu_view_simulator'),
                          label: s.menuToggleSimulator,
                          checked: c.simulatorVisible,
                          onPressed: c.toggleSimulator,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_view_snap_grid'),
                          label: s.menuSnapToGrid,
                          checked: c.snapToGrid,
                          onPressed: onToggleSnapToGrid,
                        ),
                        item(
                          key: const ValueKey('menu_view_snap_points'),
                          label: s.menuSnapToPoints,
                          checked: c.snapToPoints,
                          onPressed: onToggleSnapToPoints,
                        ),
                        item(
                          key: const ValueKey('menu_view_smart_guides'),
                          label: s.menuSmartGuides,
                          checked: c.smartGuidesEnabled,
                          onPressed: c.toggleSmartGuides,
                        ),
                        sub(
                          key: const ValueKey('menu_view_grid_spacing'),
                          label: s.menuGridSpacing,
                          icon: Icons.grid_on_rounded,
                          children: [
                            for (final mm in supportedGridSpacingsMm)
                              item(
                                key: ValueKey('menu_grid_spacing_${mm.toInt()}'),
                                label: '${mm.toInt()} mm',
                                checked: (c.gridSpacingMm - mm).abs() < 1e-4,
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
                          shortcut: 'Ctrl+G',
                          icon: Icons.group_work_outlined,
                          onPressed: canGroup ? c.groupSelectedObjects : null,
                        ),
                        item(
                          key: const ValueKey('menu_object_ungroup'),
                          label: s.menuUngroup,
                          shortcut: 'Ctrl+Shift+G',
                          icon: Icons.link_off_rounded,
                          onPressed: canUngroup ? c.ungroupSelectedObjects : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_object_flip_h'),
                          label: s.menuFlipH,
                          icon: Icons.flip_rounded,
                          onPressed: hasUnlocked
                              ? () => c.flipSelectedObjects(horizontal: true)
                              : null,
                        ),
                        item(
                          key: const ValueKey('menu_object_flip_v'),
                          label: s.menuFlipV,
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
                              icon: Icons.align_horizontal_left_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.left),
                            ),
                            item(
                              label: s.menuAlignCenterH,
                              icon: Icons.align_horizontal_center_rounded,
                              onPressed: () => c.alignSelectedObjects(
                                VectorAlignment.centerHorizontal,
                              ),
                            ),
                            item(
                              label: s.menuAlignRight,
                              icon: Icons.align_horizontal_right_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.right),
                            ),
                            const Divider(height: 6),
                            item(
                              label: s.menuAlignTop,
                              icon: Icons.align_vertical_top_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.top),
                            ),
                            item(
                              label: s.menuAlignMiddleV,
                              icon: Icons.align_vertical_center_rounded,
                              onPressed: () => c.alignSelectedObjects(
                                VectorAlignment.centerVertical,
                              ),
                            ),
                            item(
                              label: s.menuAlignBottom,
                              icon: Icons.align_vertical_bottom_rounded,
                              onPressed: () =>
                                  c.alignSelectedObjects(VectorAlignment.bottom),
                            ),
                          ],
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
                              icon: Icons.join_full_rounded,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.union)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_bool_subtract'),
                              label: s.booleanSubtract,
                              icon: Icons.join_left_rounded,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.difference)
                                  : null,
                            ),
                            item(
                              key: const ValueKey('menu_bool_intersect'),
                              label: s.booleanIntersect,
                              icon: Icons.join_inner_rounded,
                              onPressed: canBool
                                  ? () => onRunBoolean(BooleanOpKind.intersect)
                                  : null,
                            ),
                          ],
                        ),
                        item(
                          key: const ValueKey('menu_object_simplify'),
                          label: s.menuSimplifyPath,
                          icon: Icons.auto_fix_normal_rounded,
                          onPressed: hasUnlocked ? onSimplifyPath : null,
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
                          icon: Icons.auto_fix_high_rounded,
                          onPressed: canAutoroute ? c.autorouteSequence : null,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_stitch_mode_vector'),
                          label: s.menuSwitchVectorMode,
                          checked: c.workspaceMode == StudioWorkspaceMode.vector,
                          onPressed: () =>
                              c.setWorkspaceMode(StudioWorkspaceMode.vector),
                        ),
                        item(
                          key: const ValueKey('menu_stitch_mode_stitch'),
                          label: s.menuSwitchStitchMode,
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
                          checked: showSequencePanel,
                          onPressed: onToggleSequencePanel,
                        ),
                        item(
                          key: const ValueKey('menu_window_properties'),
                          label: s.menuPropertiesPanel,
                          checked: showPropertiesPanel,
                          onPressed: onTogglePropertiesPanel,
                        ),
                        const Divider(height: 6),
                        item(
                          key: const ValueKey('menu_window_reset_layout'),
                          label: s.menuResetLayout,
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
                          icon: Icons.keyboard_outlined,
                          onPressed: onShowShortcuts,
                        ),
                        item(
                          key: const ValueKey('menu_help_about'),
                          label: s.menuAbout,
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
                ('Ctrl+O', s.menuOpenProject),
                ('Ctrl+S', s.menuSaveProject),
                ('Ctrl+Shift+S', s.menuSaveProjectAs),
                ('Ctrl+Z', s.menuUndo),
                ('Ctrl+Shift+Z', s.menuRedo),
                ('Ctrl+D', s.menuDuplicate),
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
                ('M', s.isEs ? 'Selección por área (M)' : 'Box Select (M)'),
                ('E', s.toolEraser),
                ('U', s.isEs ? 'Rectángulo (U)' : 'Rectangle (U)'),
                ('O', s.isEs ? 'Elipse / Círculo (O)' : 'Ellipse / Circle (O)'),
                ('P', s.isEs ? 'Polígono / Estrella (P)' : 'Polygon / Star (P)'),
              ]),
              section(s.shortcutsCatStitchTools, [
                ('R', s.toolRunning),
                ('S', s.toolSatin),
                ('F', s.toolTatami),
              ]),
              section(s.shortcutsCatNodeEdit, [
                ('N', s.toolNodeEdit),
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
