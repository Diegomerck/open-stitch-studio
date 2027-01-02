// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/machine_preset.dart';
import '../studio/snap_engine.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import 'app_settings.dart';

/// Persistent responsive Top Menu / Mode Bar for the docked studio workspace.
/// Uses a single horizontal row on wide viewports and wraps cleanly into
/// multiple visible rows on narrower desktop/tablet widths (`1024×680`,
/// `900×650`, `768×1024`) so every action and toggle remains visible.
class TopMenuBar extends StatelessWidget {
  const TopMenuBar({
    super.key,
    required this.controller,
    required this.onImportFile,
    required this.onLoadSample,
    required this.onOpenProject,
    required this.onSaveProject,
    required this.onExportFormat,
    this.onExportPng,
    this.onExportWorksheet,
    required this.onOpenSettings,
  });

  final StudioController controller;
  final VoidCallback onImportFile;
  final VoidCallback onLoadSample;
  final VoidCallback onOpenProject;
  final VoidCallback onSaveProject;
  final ValueChanged<EmbroideryExportFormat> onExportFormat;
  final VoidCallback? onExportPng;
  final VoidCallback? onExportWorksheet;
  final VoidCallback onOpenSettings;

  static const String _customizeMenuValue = '__customize__';

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;
    final preset = settings.machinePreset;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Material(
      color: cs.surface,
      child: Container(
        key: const ValueKey('top_menu_bar_container'),
        constraints: const BoxConstraints(minHeight: 44),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth;
            final showBrandTitle = maxW >= 1560;
            final showSimulatorLabel = maxW >= 960;
            final presetMaxWidth = maxW < 840
                ? 110.0
                : (maxW < 1160 ? 136.0 : 210.0);

            final brandAndModeCluster = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Tooltip(
                  message: s.studioTitle,
                  child: Icon(
                    Icons.auto_awesome_mosaic_rounded,
                    size: 18,
                    color: cs.primary,
                  ),
                ),
                if (showBrandTitle) ...[
                  const SizedBox(width: 5),
                  Text(
                    s.studioTitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                _WorkspaceModeToggle(
                  mode: controller.workspaceMode,
                  strings: s,
                  onChanged: controller.setWorkspaceMode,
                ),
              ],
            );

            final fileEditCluster = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: s.undoTooltip,
                  onPressed: controller.canUndo ? controller.undo : null,
                  icon: const Icon(Icons.undo_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                ),
                IconButton(
                  tooltip: s.redoTooltip,
                  onPressed: controller.canRedo ? controller.redo : null,
                  icon: const Icon(Icons.redo_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                ),
                IconButton(
                  tooltip: s.openProjectTooltip,
                  onPressed: controller.isBusy ? null : onOpenProject,
                  icon: const Icon(Icons.folder_open_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                ),
                IconButton(
                  tooltip: s.saveProjectTooltip,
                  onPressed: controller.canSaveProject && !controller.isBusy
                      ? onSaveProject
                      : null,
                  icon: const Icon(Icons.save_outlined, size: 17),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: s.importPngSvgTooltip,
                  child: OutlinedButton.icon(
                    onPressed: controller.isBusy ? null : onImportFile,
                    icon: const Icon(Icons.file_open_outlined, size: 14),
                    label: Text(
                      s.importPngSvg,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: s.loadSampleTooltip,
                  child: TextButton.icon(
                    onPressed: controller.isBusy ? null : onLoadSample,
                    icon: const Icon(Icons.stars_outlined, size: 14),
                    label: Text(
                      s.loadSampleShort,
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                    ),
                  ),
                ),
              ],
            );

            final viewCluster = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (controller.isBusy) ...[
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 6),
                ],
                _ToggleIconPill(
                  icon: controller.lightFabric
                      ? Icons.wb_sunny_outlined
                      : Icons.nightlight_outlined,
                  tooltip: s.fabricToggleTooltip(controller.lightFabric),
                  selected: controller.lightFabric,
                  onTap: controller.toggleLightFabric,
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  icon: Icons.texture_rounded,
                  label: s.trueView,
                  tooltip: s.trueViewTooltip,
                  selected: controller.trueView,
                  onTap: controller.toggleTrueView,
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  icon: Icons.polyline_outlined,
                  tooltip: s.vectorsTooltip,
                  selected: controller.showVectors,
                  onTap: controller.toggleVectors,
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  icon: Icons.grain_rounded,
                  tooltip: s.menuToggleNeedleDropsTooltip,
                  selected: controller.showNeedleDrops,
                  onTap: controller.toggleNeedleDrops,
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  icon: Icons.content_cut_rounded,
                  tooltip: s.menuToggleJumpsTooltip,
                  selected: controller.showJumps,
                  onTap: controller.toggleJumps,
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  icon: Icons.crop_square_rounded,
                  tooltip: s.hoopToggleTooltip,
                  selected: controller.showHoop,
                  onTap: controller.toggleHoop,
                ),
              ],
            );

            final gridSnapCluster = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ToggleIconPill(
                  icon: Icons.grid_4x4_rounded,
                  tooltip: s.menuToggleGridTooltip,
                  selected: controller.showGrid,
                  onTap: controller.toggleGrid,
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  key: const ValueKey('toggle_snap_grid'),
                  icon: Icons.grid_on_rounded,
                  tooltip: s.snapGridTooltip,
                  selected: controller.snapToGrid,
                  onTap: () {
                    final next = !settings.snapToGrid;
                    settings.setSnapToGrid(next);
                    controller.setSnapToGrid(next);
                  },
                ),
                const SizedBox(width: 3),
                _ToggleIconPill(
                  key: const ValueKey('toggle_snap_points'),
                  icon: Icons.my_location_rounded,
                  tooltip: s.snapPointsTooltip,
                  selected: controller.snapToPoints,
                  onTap: () {
                    final next = !settings.snapToPoints;
                    settings.setSnapToPoints(next);
                    controller.setSnapToPoints(next);
                  },
                ),
                const SizedBox(width: 3),
                PopupMenuButton<double>(
                  key: const ValueKey('top_grid_spacing_button'),
                  tooltip: controller.snapToGrid
                      ? s.gridSpacingTooltip(controller.gridSpacingMm)
                      : s.gridSpacingOffTooltip,
                  onSelected: (mm) {
                    if (mm <= 0) {
                      settings.setSnapToGrid(false);
                      controller.setSnapToGrid(false);
                    } else {
                      settings.setGridSpacingMm(mm);
                      settings.setSnapToGrid(true);
                      controller.setGridSpacingMm(mm);
                      controller.setSnapToGrid(true);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem<double>(
                      key: const ValueKey('top_grid_spacing_off'),
                      value: gridSpacingOffValue,
                      child: Row(
                        children: [
                          Icon(
                            !controller.snapToGrid
                                ? Icons.check_circle_rounded
                                : Icons.circle_outlined,
                            size: 15,
                            color: !controller.snapToGrid
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              s.gridSpacingOffMenuLabel,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const PopupMenuDivider(),
                    for (final mm in supportedGridSpacingsMm)
                      PopupMenuItem<double>(
                        key: ValueKey('top_grid_spacing_${mm.toInt()}'),
                        value: mm,
                        child: Row(
                          children: [
                            Icon(
                              controller.snapToGrid &&
                                      (controller.gridSpacingMm - mm).abs() <
                                          1e-4
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 15,
                              color: controller.snapToGrid &&
                                      (controller.gridSpacingMm - mm).abs() <
                                          1e-4
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Text('${mm.toInt()} mm'),
                          ],
                        ),
                      ),
                  ],
                  child: Container(
                    key: const ValueKey('top_grid_spacing_pill'),
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainer,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: controller.snapToGrid
                            ? cs.primary
                            : cs.outlineVariant,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      controller.snapToGrid
                          ? '${controller.gridSpacingMm.toInt()}mm'
                          : s.gridSpacingOffShort,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: controller.snapToGrid
                            ? cs.primary
                            : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ],
            );

            final exportSimCluster = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ExportFormatMenuButton(
                  canExportStitches:
                      controller.canExportStitches && !controller.isBusy,
                  canExportSvg: controller.canExportSvg && !controller.isBusy,
                  strings: s,
                  onSelected: onExportFormat,
                  onExportPng: onExportPng,
                  onExportWorksheet: onExportWorksheet,
                ),
                const SizedBox(width: 6),
                _ToggleIconPill(
                  icon: Icons.play_circle_outline_rounded,
                  label: showSimulatorLabel ? s.simulator : null,
                  tooltip: s.simulatorTooltip,
                  selected: controller.simulatorVisible,
                  onTap: controller.toggleSimulator,
                ),
              ],
            );

            final appCluster = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _MachinePresetMenuButton(
                  preset: preset,
                  availablePresets: settings.availableMachinePresets,
                  strings: s,
                  maxLabelWidth: presetMaxWidth,
                  onSelected: (value) {
                    if (value == _customizeMenuValue) {
                      onOpenSettings();
                    } else {
                      settings.setMachinePresetId(value);
                    }
                  },
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: s.languageToggleTooltip,
                  child: Material(
                    color: cs.surfaceContainer,
                    borderRadius: BorderRadius.circular(6),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => settings.setLanguage(
                        settings.language == AppLanguage.es
                            ? AppLanguage.en
                            : AppLanguage.es,
                      ),
                      child: Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: cs.outlineVariant),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          settings.language == AppLanguage.es ? 'ES' : 'EN',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                IconButton(
                  tooltip: isDark ? s.switchToLightMode : s.switchToDarkMode,
                  onPressed: () => settings.setThemeMode(
                    isDark ? ThemeMode.light : ThemeMode.dark,
                  ),
                  icon: Icon(
                    isDark
                        ? Icons.light_mode_rounded
                        : Icons.dark_mode_rounded,
                    size: 17,
                  ),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                ),
                IconButton(
                  tooltip: s.settingsTab,
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.settings_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                ),
              ],
            );

            // Wrap gracefully lays out on 1 single row when all clusters fit
            // (wide desktop monitors) and expands cleanly into multiple
            // visible rows on 1400/1280/1024/900/768 widths with zero overflow
            // or hidden horizontal scrolling.
            return SizedBox(
              width: maxW,
              child: Wrap(
                key: const ValueKey('top_menu_bar_wrap'),
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.start,
                children: [
                  brandAndModeCluster,
                  fileEditCluster,
                  viewCluster,
                  gridSnapCluster,
                  exportSimCluster,
                  appCluster,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _WorkspaceModeToggle extends StatelessWidget {
  const _WorkspaceModeToggle({
    required this.mode,
    required this.strings,
    required this.onChanged,
  });

  final StudioWorkspaceMode mode;
  final AppStrings strings;
  final ValueChanged<StudioWorkspaceMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget segment({
      required Key key,
      required IconData icon,
      required String label,
      required String tooltip,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 250),
        child: Material(
          color: selected ? cs.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(5),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: key,
            onTap: onTap,
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 13.5,
                    color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          segment(
            key: const ValueKey('mode_toggle_vector'),
            icon: Icons.polyline_rounded,
            label: strings.workspaceModeVector,
            tooltip: strings.workspaceModeVectorTooltip,
            selected: mode == StudioWorkspaceMode.vector,
            onTap: () => onChanged(StudioWorkspaceMode.vector),
          ),
          const SizedBox(width: 2),
          segment(
            key: const ValueKey('mode_toggle_stitch'),
            icon: Icons.gesture_rounded,
            label: strings.workspaceModeStitch,
            tooltip: strings.workspaceModeStitchTooltip,
            selected: mode == StudioWorkspaceMode.stitch,
            onTap: () => onChanged(StudioWorkspaceMode.stitch),
          ),
        ],
      ),
    );
  }
}

class _ToggleIconPill extends StatelessWidget {
  const _ToggleIconPill({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.label,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected ? cs.primaryContainer : cs.surfaceContainer;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final border = selected ? cs.primary : cs.outlineVariant;

    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 250),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 30,
            padding: EdgeInsets.symmetric(horizontal: label != null ? 8 : 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                if (label != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    label!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ExportFormatMenuButton extends StatelessWidget {
  const _ExportFormatMenuButton({
    required this.canExportStitches,
    required this.canExportSvg,
    required this.strings,
    required this.onSelected,
    this.onExportPng,
    this.onExportWorksheet,
  });

  final bool canExportStitches;
  final bool canExportSvg;
  final AppStrings strings;
  final ValueChanged<EmbroideryExportFormat> onSelected;
  final VoidCallback? onExportPng;
  final VoidCallback? onExportWorksheet;

  static const String _worksheetValue = '__worksheet__';
  static const String _pngValue = '__png__';

  String _labelFor(EmbroideryExportFormat format) => switch (format) {
        EmbroideryExportFormat.pes => strings.exportFormatPesLabel,
        EmbroideryExportFormat.dst => strings.exportFormatDstLabel,
        EmbroideryExportFormat.jef => strings.exportFormatJefLabel,
        EmbroideryExportFormat.exp => strings.exportFormatExpLabel,
        EmbroideryExportFormat.vp3 => strings.exportFormatVp3Label,
        EmbroideryExportFormat.xxx => strings.exportFormatXxxLabel,
        EmbroideryExportFormat.hus => strings.exportFormatHusLabel,
        EmbroideryExportFormat.svg => strings.exportFormatSvgLabel,
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final enabled = canExportStitches || canExportSvg;
    final bg = enabled
        ? cs.primary
        : cs.onSurface.withValues(alpha: 0.12);
    final fg = enabled
        ? cs.onPrimary
        : cs.onSurface.withValues(alpha: 0.38);

    return PopupMenuButton<Object>(
      enabled: enabled,
      tooltip: strings.exportMenuTooltip,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 360),
      onSelected: (value) {
        if (value == _worksheetValue) {
          onExportWorksheet?.call();
        } else if (value == _pngValue) {
          onExportPng?.call();
        } else if (value is EmbroideryExportFormat) {
          onSelected(value);
        }
      },
      itemBuilder: (context) => [
        for (final format in const [
          EmbroideryExportFormat.pes,
          EmbroideryExportFormat.dst,
          EmbroideryExportFormat.jef,
          EmbroideryExportFormat.exp,
          EmbroideryExportFormat.vp3,
          EmbroideryExportFormat.xxx,
          EmbroideryExportFormat.hus,
        ])
          PopupMenuItem<Object>(
            value: format,
            enabled: canExportStitches,
            child: Row(
              children: [
                Icon(
                  Icons.download_rounded,
                  size: 16,
                  color: canExportStitches ? cs.primary : cs.outline,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _labelFor(format),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<Object>(
          value: EmbroideryExportFormat.svg,
          enabled: canExportSvg,
          child: Row(
            children: [
              Icon(
                Icons.polyline_rounded,
                size: 16,
                color: canExportSvg ? cs.primary : cs.outline,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _labelFor(EmbroideryExportFormat.svg),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
        if (onExportPng != null)
          PopupMenuItem<Object>(
            value: _pngValue,
            enabled: canExportSvg,
            child: Row(
              children: [
                Icon(
                  Icons.image_outlined,
                  size: 16,
                  color: canExportSvg ? cs.primary : cs.outline,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    strings.exportFormatPngLabel,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        if (onExportWorksheet != null)
          PopupMenuItem<Object>(
            value: _worksheetValue,
            enabled: enabled,
            child: Row(
              children: [
                Icon(
                  Icons.description_outlined,
                  size: 16,
                  color: enabled ? cs.primary : cs.outline,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    strings.exportWorksheetLabel,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: 30,
          padding: const EdgeInsets.only(left: 10, right: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.download_rounded, size: 14, color: fg),
              const SizedBox(width: 5),
              Text(
                strings.exportShort,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
              Icon(Icons.arrow_drop_down_rounded, size: 16, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

class _MachinePresetMenuButton extends StatelessWidget {
  const _MachinePresetMenuButton({
    required this.preset,
    required this.availablePresets,
    required this.strings,
    required this.onSelected,
    this.maxLabelWidth = 210.0,
  });

  final MachinePreset preset;
  final List<MachinePreset> availablePresets;
  final AppStrings strings;
  final ValueChanged<String> onSelected;
  final double maxLabelWidth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: strings.machinePresetTitle,
      onSelected: onSelected,
      itemBuilder: (context) => [
        for (final option in availablePresets)
          PopupMenuItem<String>(
            value: option.id,
            child: Row(
              children: [
                Icon(
                  option.id == preset.id
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  size: 16,
                  color: option.id == preset.id
                      ? cs.primary
                      : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.machinePresetDisplayName(option),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  '${option.hoopWidthMm.toInt()}×${option.hoopHeightMm.toInt()} mm',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: TopMenuBar._customizeMenuValue,
          child: Row(
            children: [
              Icon(Icons.tune_rounded, size: 16, color: cs.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  strings.customizeMachineOption,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ],
      child: Material(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: cs.outlineVariant),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.precision_manufacturing_outlined,
                size: 14,
                color: cs.primary,
              ),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxLabelWidth),
                child: Text(
                  '${strings.machinePresetDisplayName(preset)} · ${preset.hoopWidthMm.toInt()}×${preset.hoopHeightMm.toInt()} mm',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.arrow_drop_down_rounded,
                size: 16,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
