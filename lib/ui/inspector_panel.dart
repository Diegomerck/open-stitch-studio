import 'dart:math' as math;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../exporters/brother_palette.dart';
import '../l10n/app_strings.dart';
import '../src/rust/geom/boolean.dart';
import '../src/rust/model/element.dart';
import '../src/rust/trace/vtracer_engine.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import 'app_settings.dart';
import 'sequence_panel.dart';

/// Right-bottom Context-Sensitive Properties Inspector:
/// - Nothing selected: Global `vtracer` 1.0 tracing + physical sizing & hoop.
/// - 1 object selected: Individual stitch type, angle, density, pull comp,
///   underlay, lock stitches, visibility & delete.
/// - 2+ objects selected: Batch stitch type, color & delete.
class InspectorPanel extends StatefulWidget {
  const InspectorPanel({
    super.key,
    required this.controller,
  });

  final StudioController controller;

  @override
  State<InspectorPanel> createState() => _InspectorPanelState();
}

class _InspectorPanelState extends State<InspectorPanel> {
  final TextEditingController _labelCtrl = TextEditingController();
  final TextEditingController _widthCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();
  final FocusNode _labelFocus = FocusNode();
  final FocusNode _widthFocus = FocusNode();
  final FocusNode _heightFocus = FocusNode();
  double _simplifyToleranceMm = 0.25;

  Future<void> _runSimplify(
    BuildContext context,
    StudioController c,
    AppStrings s,
  ) async {
    final res = await c.simplifySelectedObjects(_simplifyToleranceMm);
    if (!context.mounted) return;
    final msg = res.afterNodes < res.beforeNodes
        ? s.simplifiedNodesMessage(res.beforeNodes, res.afterNodes)
        : s.simplifyNoChangeMessage;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _runBoolean(
    BuildContext context,
    StudioController c,
    BooleanOpKind op,
    AppStrings s,
  ) async {
    final ok = await c.applyBooleanOp(op);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s.booleanEmptyResultMessage),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _syncControllers();
  }

  @override
  void didUpdateWidget(covariant InspectorPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncControllers();
  }

  @override
  void dispose() {
    _labelCtrl.dispose();
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    _labelFocus.dispose();
    _widthFocus.dispose();
    _heightFocus.dispose();
    super.dispose();
  }

  void _syncControllers() {
    final c = widget.controller;
    if (!_labelFocus.hasFocus && _labelCtrl.text != c.designLabel) {
      _labelCtrl.text = c.designLabel;
    }
    final wStr = c.targetWidthMm.toStringAsFixed(1);
    if (!_widthFocus.hasFocus && _widthCtrl.text != wStr) {
      _widthCtrl.text = wStr;
    }
    final hStr = c.targetHeightMm.toStringAsFixed(1);
    if (!_heightFocus.hasFocus && _heightCtrl.text != hStr) {
      _heightCtrl.text = hStr;
    }
  }

  @override
  Widget build(BuildContext context) {
    _syncControllers();
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final c = widget.controller;
    final selected = c.selectedItems;

    return Material(
      color: cs.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              border: Border(
                top: BorderSide(color: cs.outlineVariant),
                bottom: BorderSide(color: cs.outlineVariant),
              ),
            ),
            child: Row(
              children: [
                Icon(Icons.tune_rounded, size: 15, color: cs.primary),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.propertiesHeader,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: cs.onSurface,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (selected.isNotEmpty)
                  Flexible(
                    child: TextButton(
                      onPressed: c.clearSelection,
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: Text(
                        s.clearSelection,
                        style: const TextStyle(fontSize: 10.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Scrollable body
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(10),
              children: c.workspaceMode == StudioWorkspaceMode.vector
                  ? [
                      if (selected.isEmpty) ...[
                        _buildGlobalTraceSection(context, c, s),
                        const SizedBox(height: 10),
                        _buildDocumentSizingSection(context, c, s),
                      ] else if (selected.length == 1) ...[
                        _buildVectorSingleObjectSection(
                          context,
                          c,
                          selected.first,
                          s,
                        ),
                      ] else ...[
                        _buildVectorMultiSelectSection(
                          context,
                          c,
                          selected,
                          s,
                        ),
                      ],
                    ]
                  : [
                      if (selected.isEmpty) ...[
                        _buildStitchSummarySection(context, c, s),
                        const SizedBox(height: 10),
                        _buildDocumentSizingSection(context, c, s),
                      ] else if (selected.length == 1) ...[
                        _buildSingleObjectSection(
                          context,
                          c,
                          selected.first,
                          s,
                        ),
                      ] else ...[
                        _buildMultiSelectSection(context, c, selected, s),
                      ],
                    ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Global Tracing (when nothing is selected)
  // ---------------------------------------------------------------------------

  Widget _buildGlobalTraceSection(
    BuildContext context,
    StudioController c,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final cfg = c.traceConfig;

    return _SectionCard(
      title: s.globalTraceHeader,
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          s.cutoutBadge,
          style: TextStyle(
            fontSize: 9.5,
            fontWeight: FontWeight.w600,
            color: cs.onPrimaryContainer,
          ),
        ),
      ),
      children: [
        Text(
          s.clusteringModeLabel,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, segConstraints) {
            final segBtn = SegmentedButton<TraceClusteringMode>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              segments: [
                ButtonSegment(
                  value: TraceClusteringMode.colorCluster,
                  label: Text(
                    s.clusteringColorCluster,
                    style: const TextStyle(fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
                ButtonSegment(
                  value: TraceClusteringMode.watershed,
                  label: Text(
                    s.clusteringWatershed,
                    style: const TextStyle(fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
                ButtonSegment(
                  value: TraceClusteringMode.binary,
                  label: Text(
                    s.clusteringBinary,
                    style: const TextStyle(fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                  ),
                ),
              ],
              selected: {cfg.clustering},
              onSelectionChanged: (set) => c.updateTraceConfig(
                copyTraceConfig(cfg, clustering: set.first),
              ),
            );
            if (segConstraints.maxWidth < 220) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: segBtn,
              );
            }
            return SizedBox(width: double.infinity, child: segBtn);
          },
        ),
        const SizedBox(height: 10),
        _LabeledSlider(
          label: s.targetWidth,
          valueText: '${cfg.targetWidthMm.round()} mm',
          value: cfg.targetWidthMm.clamp(20.0, 260.0),
          min: 20.0,
          max: 260.0,
          divisions: 48,
          onChanged: (v) => c.updateTraceConfig(
            copyTraceConfig(cfg, targetWidthMm: v),
          ),
        ),
        _LabeledSlider(
          label: s.maxColorsLabel,
          valueText: cfg.maxColors == null ? s.autoLabel : '${cfg.maxColors}',
          value: (cfg.maxColors ?? 0).toDouble().clamp(0.0, 12.0),
          min: 0.0,
          max: 12.0,
          divisions: 12,
          onChanged: (v) {
            final n = v.round();
            c.updateTraceConfig(
              copyTraceConfig(cfg, maxColors: n == 0 ? null : n),
            );
          },
        ),
        _LabeledSlider(
          label: s.colorPrecisionLabel,
          valueText: '${cfg.colorPrecision}',
          value: cfg.colorPrecision.toDouble().clamp(1.0, 8.0),
          min: 1.0,
          max: 8.0,
          divisions: 7,
          onChanged: (v) => c.updateTraceConfig(
            copyTraceConfig(cfg, colorPrecision: v.round()),
          ),
        ),
        _LabeledSlider(
          label: s.filterSpeckleLabel,
          valueText: '${cfg.filterSpeckle} px',
          value: cfg.filterSpeckle.toDouble().clamp(0.0, 16.0),
          min: 0.0,
          max: 16.0,
          divisions: 16,
          onChanged: (v) => c.updateTraceConfig(
            copyTraceConfig(cfg, filterSpeckle: v.round()),
          ),
        ),
        _SafeSwitchTile(
          title: s.removeBackgroundTitle,
          value: cfg.removeBackground,
          onChanged: (v) => c.updateTraceConfig(
            copyTraceConfig(cfg, removeBackground: v),
          ),
        ),
        _SafeSwitchTile(
          title: s.snapDarkOutlinesTitle,
          value: cfg.snapDarkOutlines,
          onChanged: (v) => c.updateTraceConfig(
            copyTraceConfig(cfg, snapDarkOutlines: v),
          ),
        ),
        const SizedBox(height: 6),
        FilledButton.tonalIcon(
          onPressed: (c.hasRasterSource || c.isSvgSource) && !c.isBusy
              ? () => c.retraceSourceImage()
              : null,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(
            s.retraceImageButton,
            style: const TextStyle(fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentSizingSection(
    BuildContext context,
    StudioController c,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final preset = c.machinePreset;
    final overflow = c.exceedsHoop;

    return _SectionCard(
      title: s.documentSettingsHeader,
      children: [
        if (overflow) ...[
          Container(
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: cs.errorContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: cs.onErrorContainer,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    s.hoopOverflowDetail(
                      s.machinePresetDisplayName(preset),
                      c.effectiveWidthMm,
                      c.effectiveHeightMm,
                      preset.hoopWidthMm,
                      preset.hoopHeightMm,
                    ),
                    style: TextStyle(
                      fontSize: 10.5,
                      color: cs.onErrorContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        TextField(
          controller: _labelCtrl,
          focusNode: _labelFocus,
          maxLength: 16,
          decoration: InputDecoration(
            labelText: s.designLabelField,
            isDense: true,
            border: const OutlineInputBorder(),
            counterText: '',
          ),
          style: const TextStyle(fontSize: 12),
          onSubmitted: c.setDesignLabel,
          onChanged: c.setDesignLabel,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _widthCtrl,
                focusNode: _widthFocus,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: s.widthMmLabel,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                style: const TextStyle(fontSize: 12),
                onSubmitted: (text) {
                  final v = double.tryParse(text.replaceAll(',', '.'));
                  if (v != null) c.setPhysicalSize(widthMm: v);
                },
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: c.lockAspectRatio
                  ? s.lockAspectRatioTooltip
                  : s.unlockAspectRatioTooltip,
              icon: Icon(
                c.lockAspectRatio ? Icons.link_rounded : Icons.link_off_rounded,
                size: 18,
                color: c.lockAspectRatio ? cs.primary : cs.onSurfaceVariant,
              ),
              onPressed: () => c.setLockAspectRatio(!c.lockAspectRatio),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                controller: _heightCtrl,
                focusNode: _heightFocus,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: s.heightMmLabel,
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                style: const TextStyle(fontSize: 12),
                onSubmitted: (text) {
                  final v = double.tryParse(text.replaceAll(',', '.'));
                  if (v != null) c.setPhysicalSize(heightMm: v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _LabeledSlider(
          label: s.rotationLabel,
          tooltip: s.rotationTooltip,
          valueText: '${c.rotationDeg.round()}°',
          value: c.rotationDeg.clamp(0.0, 360.0),
          min: 0.0,
          max: 360.0,
          divisions: 72,
          onChanged: (v) => c.setRotationDeg(v),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${s.hoopPositionLabel}: X ${c.offsetXMm.toStringAsFixed(1)} · Y ${c.offsetYMm.toStringAsFixed(1)} mm',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
            TextButton.icon(
              onPressed: c.centerInHoop,
              icon: const Icon(Icons.filter_center_focus_rounded, size: 14),
              label: Text(
                s.centerInHoop,
                style: const TextStyle(fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Stitch Mode Summary (when nothing is selected)
  // ---------------------------------------------------------------------------

  Widget _buildStitchSummarySection(
    BuildContext context,
    StudioController c,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final plan = c.stitchPlan;
    final totalStitches = plan?.totalStitches ?? 0;
    final totalJumps = (plan?.totalJumps ?? 0) + (plan?.totalTrims ?? 0);
    final blocks = plan?.blocks.length ?? 0;

    return _SectionCard(
      title: s.stitchSummaryHeader,
      children: [
        Text(
          s.stitchSummaryEmpty,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _MetricChip(label: s.statusStitches(totalStitches)),
            _MetricChip(label: s.stitchSummaryColors(blocks)),
            _MetricChip(label: s.statusJumpsTrims(totalJumps)),
          ],
        ),
        const SizedBox(height: 10),
        FilledButton.tonalIcon(
          onPressed: c.activeItems.length > 1
              ? () => c.autorouteSequence()
              : null,
          icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
          label: Text(
            s.autorouteButton,
            style: const TextStyle(fontSize: 11.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: () => c.setWorkspaceMode(StudioWorkspaceMode.vector),
          icon: const Icon(Icons.polyline_rounded, size: 16),
          label: Text(
            s.switchToVectorModeButton,
            style: const TextStyle(fontSize: 11.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Vector Mode Single & Multi-Select Inspectors
  // ---------------------------------------------------------------------------

  Widget _buildVectorSingleObjectSection(
    BuildContext context,
    StudioController c,
    StudioItem item,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final pathCount = item.baseObject.polygons.length +
        (item.baseObject.satinRails != null ? 2 : 0);
    final nodeCount = objectVertexCount(item.baseObject);

    return _SectionCard(
      title: s.vectorShapeHeader,
      trailing: Tooltip(
        message: s.applyColorTooltip,
        child: Material(
          color: Color(item.argb),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: BorderSide(color: cs.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () async {
              final chosen = await showBrotherColorPickerDialog(
                context,
                currentIndex: item.brotherIndex,
              );
              if (chosen != null) {
                c.updateObjectColor(item.id, chosen);
              }
            },
            child: const SizedBox(width: 24, height: 18),
          ),
        ),
      ),
      children: [
        Text(
          '#${item.brotherIndex} ${item.brotherName}',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        Text(
          s.vectorGeometrySummary(pathCount, nodeCount),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        if (item.groupId != null) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              ActionChip(
                avatar: const Icon(Icons.group_work_outlined, size: 14),
                label: Text(
                  s.selectGroupAction(item.groupId!),
                  style: const TextStyle(fontSize: 10.5),
                ),
                visualDensity: VisualDensity.compact,
                onPressed: () => c.selectGroup(item.groupId!),
              ),
              OutlinedButton.icon(
                onPressed: c.ungroupSelectedObjects,
                icon: const Icon(Icons.link_off_rounded, size: 14),
                label: Text(
                  s.ungroupSelectedAction,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: item.locked
              ? null
              : () => c.setActiveTool(StudioTool.nodeEdit),
          icon: const Icon(Icons.timeline_rounded, size: 16),
          label: Text(
            s.editNodesAction,
            style: const TextStyle(fontSize: 11.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const Divider(height: 16),
        _buildAppearanceSection(
          context,
          c,
          s,
          enabled: !item.locked && !c.isBusy,
          hasFill: item.hasFill,
          fillBrotherIndex: item.brotherIndex,
          fillColorArgb: item.argb,
          fillColorName: item.brotherName,
          strokeColorIndex: item.strokeColorIndex,
          strokeWidthMm: item.strokeWidthMm,
          onToggleFill: (v) => c.updateObjectFillEnabled(item.id, v),
          onPickFillColor: (chosen) => c.updateObjectColor(item.id, chosen),
          onToggleStroke: (v) {
            if (v) {
              c.updateObjectStroke(
                item.id,
                strokeColorIndex: item.strokeColorIndex ?? 20,
                strokeWidthMm:
                    item.strokeWidthMm > 0 ? item.strokeWidthMm : 0.6,
              );
            } else {
              c.updateObjectStroke(item.id, clearStroke: true);
            }
          },
          onPickStrokeColor: (chosen) => c.updateObjectStroke(
            item.id,
            strokeColorIndex: chosen.index,
            strokeWidthMm: item.strokeWidthMm > 0 ? item.strokeWidthMm : 0.6,
          ),
          onStrokeWidthChanged: (w) => c.updateObjectStroke(
            item.id,
            strokeColorIndex: item.strokeColorIndex ?? 20,
            strokeWidthMm: w,
            recordUndo: false,
          ),
        ),
        const Divider(height: 16),
        Text(
          s.transformAlignHeader,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        _VectorTransformAlignBar(controller: c, strings: s),
        const Divider(height: 14),
        _VectorSimplifySection(
          toleranceMm: _simplifyToleranceMm,
          enabled: !item.locked && !c.isBusy,
          strings: s,
          onToleranceChanged: (v) =>
              setState(() => _simplifyToleranceMm = v),
          onSimplify: () => _runSimplify(context, c, s),
        ),
        const Divider(height: 14),
        _SafeSwitchTile(
          title: s.objectLocked,
          value: item.locked,
          onChanged: (_) => c.toggleObjectLock(item.id),
        ),
        _SafeSwitchTile(
          title: s.objectVisible,
          value: item.visible,
          onChanged: (_) => c.toggleObjectVisibility(item.id),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => c.setWorkspaceMode(StudioWorkspaceMode.stitch),
          icon: const Icon(Icons.gesture_rounded, size: 16),
          label: Text(
            s.switchToStitchModeButton,
            style: const TextStyle(fontSize: 11.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: item.locked ? null : () => c.excludeObjects({item.id}),
          icon: Icon(Icons.delete_outline_rounded, size: 16, color: cs.error),
          label: Text(
            s.deleteExcludeObject,
            style: TextStyle(color: cs.error, fontSize: 12),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: cs.error.withValues(alpha: 0.6)),
          ),
        ),
        if (c.excludedCount > 0) ...[
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: c.restoreAllExcluded,
            icon: const Icon(Icons.restore_rounded, size: 16),
            label: Text(
              '${s.restoreDeleted} (${c.excludedCount})',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildAppearanceSection(
    BuildContext context,
    StudioController c,
    AppStrings s, {
    required bool enabled,
    required bool hasFill,
    required int fillBrotherIndex,
    required int fillColorArgb,
    required String fillColorName,
    required int? strokeColorIndex,
    required double strokeWidthMm,
    required ValueChanged<bool> onToggleFill,
    required ValueChanged<BrotherThreadColor> onPickFillColor,
    required ValueChanged<bool> onToggleStroke,
    required ValueChanged<BrotherThreadColor> onPickStrokeColor,
    required ValueChanged<double> onStrokeWidthChanged,
  }) {
    final cs = Theme.of(context).colorScheme;
    final hasStroke = strokeColorIndex != null && strokeWidthMm > 0;
    final strokeColor =
        strokeColorIndex == null ? null : BrotherPalette.byIndex(strokeColorIndex);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          s.appearanceHeader,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        // Fill row
        Row(
          children: [
            SizedBox(
              width: 58,
              child: Text(
                s.appearanceFillLabel,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
            Tooltip(
              message: s.appearanceFillColorTooltip,
              child: Material(
                color: hasFill ? Color(fillColorArgb) : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                  side: BorderSide(color: cs.outline),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('appearance_fill_swatch'),
                  onTap: !enabled
                      ? null
                      : () async {
                          final chosen = await showBrotherColorPickerDialog(
                            context,
                            currentIndex: fillBrotherIndex,
                          );
                          if (chosen != null) {
                            onPickFillColor(chosen);
                          }
                        },
                  child: SizedBox(
                    width: 26,
                    height: 20,
                    child: hasFill
                        ? null
                        : Icon(
                            Icons.block_rounded,
                            size: 13,
                            color: cs.onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasFill ? '#$fillBrotherIndex $fillColorName' : s.appearanceNoneLabel,
                style: TextStyle(fontSize: 10.5, color: cs.onSurface),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Switch(
              key: const ValueKey('appearance_fill_toggle'),
              value: hasFill,
              onChanged: enabled ? onToggleFill : null,
            ),
          ],
        ),
        const SizedBox(height: 4),
        // Stroke row
        Row(
          children: [
            SizedBox(
              width: 58,
              child: Text(
                s.appearanceStrokeLabel,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
            Tooltip(
              message: s.appearanceStrokeColorTooltip,
              child: Material(
                color: hasStroke && strokeColor != null
                    ? Color(strokeColor.argb)
                    : Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5),
                  side: BorderSide(color: cs.outline),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('appearance_stroke_swatch'),
                  onTap: !enabled
                      ? null
                      : () async {
                          final chosen = await showBrotherColorPickerDialog(
                            context,
                            currentIndex: strokeColorIndex ?? 20,
                          );
                          if (chosen != null) {
                            onPickStrokeColor(chosen);
                          }
                        },
                  child: SizedBox(
                    width: 26,
                    height: 20,
                    child: hasStroke
                        ? null
                        : Icon(
                            Icons.block_rounded,
                            size: 13,
                            color: cs.onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasStroke && strokeColor != null
                    ? '#${strokeColor.index} ${strokeColor.name}'
                    : s.appearanceNoneLabel,
                style: TextStyle(fontSize: 10.5, color: cs.onSurface),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Switch(
              key: const ValueKey('appearance_stroke_toggle'),
              value: hasStroke,
              onChanged: enabled ? onToggleStroke : null,
            ),
          ],
        ),
        // Stroke width slider
        if (hasStroke) ...[
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  s.appearanceStrokeWidthLabel,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
              Text(
                '${strokeWidthMm.toStringAsFixed(1)} mm',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('appearance_stroke_width_slider'),
            value: strokeWidthMm.clamp(0.2, 6.0),
            min: 0.2,
            max: 6.0,
            divisions: 58,
            onChangeStart: enabled ? (_) => c.beginAppearanceEdit() : null,
            onChanged: enabled ? onStrokeWidthChanged : null,
            onChangeEnd: enabled ? (_) => c.endAppearanceEdit() : null,
          ),
        ],
        const SizedBox(height: 2),
        Text(
          s.appearanceNonDestructiveNote,
          style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildVectorMultiSelectSection(
    BuildContext context,
    StudioController c,
    List<StudioItem> selected,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final totalNodes = selected.fold<int>(
      0,
      (sum, item) => sum + objectVertexCount(item.baseObject),
    );
    final canBool = c.canRunBooleanOps && !c.isBusy;
    final hasUnlocked = selected.any((i) => !i.locked) && !c.isBusy;

    return _SectionCard(
      title: s.selectedObjectsTitle.toUpperCase(),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                s.selectedObjectsCount(selected.length),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              s.vectorNodesCount(totalNodes),
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          s.booleanOpsHeader,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            Tooltip(
              message: s.booleanUnionTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('boolean_union_button'),
                onPressed: canBool
                    ? () => _runBoolean(context, c, BooleanOpKind.union, s)
                    : null,
                icon: const Icon(Icons.join_full_rounded, size: 14),
                label: Text(
                  s.booleanUnion,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                ),
              ),
            ),
            Tooltip(
              message: s.booleanSubtractTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('boolean_subtract_button'),
                onPressed: canBool
                    ? () =>
                        _runBoolean(context, c, BooleanOpKind.difference, s)
                    : null,
                icon: const Icon(Icons.join_left_rounded, size: 14),
                label: Text(
                  s.booleanSubtract,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                ),
              ),
            ),
            Tooltip(
              message: s.booleanIntersectTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('boolean_intersect_button'),
                onPressed: canBool
                    ? () => _runBoolean(context, c, BooleanOpKind.intersect, s)
                    : null,
                icon: const Icon(Icons.join_inner_rounded, size: 14),
                label: Text(
                  s.booleanIntersect,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                ),
              ),
            ),
          ],
        ),
        const Divider(height: 12),
        _VectorSimplifySection(
          toleranceMm: _simplifyToleranceMm,
          enabled: hasUnlocked,
          strings: s,
          compact: true,
          onToleranceChanged: (v) =>
              setState(() => _simplifyToleranceMm = v),
          onSimplify: () => _runSimplify(context, c, s),
        ),
        const Divider(height: 12),
        Text(
          s.transformAlignHeader,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        _VectorTransformAlignBar(controller: c, strings: s),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            FilledButton.tonalIcon(
              onPressed: c.groupSelectedObjects,
              icon: const Icon(Icons.group_work_outlined, size: 14),
              label: Text(
                s.groupSelectedAction,
                style: const TextStyle(fontSize: 10.5),
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
            if (c.canUngroupSelection)
              OutlinedButton.icon(
                onPressed: c.ungroupSelectedObjects,
                icon: const Icon(Icons.link_off_rounded, size: 14),
                label: Text(
                  s.ungroupSelectedAction,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final chosen = await showBrotherColorPickerDialog(
                  context,
                  currentIndex: selected.first.brotherIndex,
                );
                if (chosen != null) {
                  c.batchUpdateSelectedColor(chosen);
                }
              },
              icon: const Icon(Icons.palette_outlined, size: 14),
              label: Text(
                s.batchColorLabel,
                style: const TextStyle(fontSize: 10.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => c.setWorkspaceMode(StudioWorkspaceMode.stitch),
              icon: const Icon(Icons.gesture_rounded, size: 14),
              label: Text(
                s.switchToStitchModeButton,
                style: const TextStyle(fontSize: 10.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FilledButton.icon(
          onPressed: c.excludeSelectedObjects,
          icon: const Icon(Icons.delete_outline_rounded, size: 15),
          label: Text(
            s.deleteSelectedBatch(selected.length),
            style: const TextStyle(fontSize: 11.5),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: FilledButton.styleFrom(
            backgroundColor: cs.error,
            foregroundColor: cs.onError,
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            minimumSize: const Size(0, 30),
          ),
        ),
        const Divider(height: 12),
        _buildAppearanceSection(
          context,
          c,
          s,
          enabled: hasUnlocked,
          hasFill: selected.first.hasFill,
          fillBrotherIndex: selected.first.brotherIndex,
          fillColorArgb: selected.first.argb,
          fillColorName: selected.first.brotherName,
          strokeColorIndex: selected.first.strokeColorIndex,
          strokeWidthMm: selected.first.strokeWidthMm,
          onToggleFill: c.batchUpdateSelectedFillEnabled,
          onPickFillColor: c.batchUpdateSelectedColor,
          onToggleStroke: (v) {
            if (v) {
              c.batchUpdateSelectedStroke(
                strokeColorIndex: selected.first.strokeColorIndex ?? 20,
                strokeWidthMm: selected.first.strokeWidthMm > 0
                    ? selected.first.strokeWidthMm
                    : 0.6,
              );
            } else {
              c.batchUpdateSelectedStroke(clearStroke: true);
            }
          },
          onPickStrokeColor: (chosen) => c.batchUpdateSelectedStroke(
            strokeColorIndex: chosen.index,
            strokeWidthMm: selected.first.strokeWidthMm > 0
                ? selected.first.strokeWidthMm
                : 0.6,
          ),
          onStrokeWidthChanged: (w) => c.batchUpdateSelectedStroke(
            strokeColorIndex: selected.first.strokeColorIndex ?? 20,
            strokeWidthMm: w,
            recordUndo: false,
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Single Selected Object Inspector
  // ---------------------------------------------------------------------------

  Widget _buildSingleObjectSection(
    BuildContext context,
    StudioController c,
    StudioItem item,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final p = item.baseObject.params;
    final maxMachineLen = math.max(3.0, c.machinePreset.maxStitchLengthMm);

    return _SectionCard(
      title: s.selectedObject,
      trailing: Tooltip(
        message: s.applyColorTooltip,
        child: Material(
          color: Color(item.argb),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(5),
            side: BorderSide(color: cs.outline),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () async {
              final chosen = await showBrotherColorPickerDialog(
                context,
                currentIndex: item.brotherIndex,
              );
              if (chosen != null) {
                c.updateObjectColor(item.id, chosen);
              }
            },
            child: const SizedBox(width: 24, height: 18),
          ),
        ),
      ),
      children: [
        Text(
          '#${item.brotherIndex} ${item.brotherName}',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          s.stitchTypeLabel,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        _StitchTypePicker(
          selected: item.stitchType,
          strings: s,
          onChanged: (t) => c.updateObjectStitchType(item.id, t),
        ),
        const SizedBox(height: 10),

        // Context-specific stitch parameters
        if (item.stitchType == StitchType.tatamiFill ||
            item.stitchType == StitchType.tatamiWithOutline) ...[
          _StitchAngleControl(
            label: s.stitchAngleLabel,
            tooltip: s.stitchAngleTooltip,
            value: p.angleDeg,
            strings: s,
            onChanged: (v) =>
                c.updateObjectParams(item.id, copyStitchParams(p, angleDeg: v)),
            onPresetSelected: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, angleDeg: v),
              immediate: true,
            ),
          ),
          _LabeledSlider(
            label: s.rowDensity,
            tooltip: s.rowDensityTooltip,
            valueText: '${p.rowSpacingMm.toStringAsFixed(2)} mm',
            value: p.rowSpacingMm.clamp(0.25, 1.00),
            min: 0.25,
            max: 1.00,
            divisions: 15,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, rowSpacingMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.maxStitchLength,
            tooltip: s.maxStitchLengthTooltip,
            valueText: '${p.maxStitchLengthMm.toStringAsFixed(1)} mm',
            value: p.maxStitchLengthMm.clamp(1.5, maxMachineLen),
            min: 1.5,
            max: maxMachineLen,
            divisions: ((maxMachineLen - 1.5) * 2).round().clamp(1, 30),
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, maxStitchLengthMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.staggerRowsLabel,
            valueText: '${p.staggers}',
            value: p.staggers.toDouble().clamp(2.0, 6.0),
            min: 2.0,
            max: 6.0,
            divisions: 4,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, staggers: v.round()),
            ),
          ),
          _LabeledSlider(
            label: s.pullCompLabel,
            tooltip: s.pullCompTooltip,
            valueText: '${p.pullCompMm.toStringAsFixed(2)} mm',
            value: p.pullCompMm.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, pullCompMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.expandShapeLabel,
            valueText: '${p.expandMm.toStringAsFixed(2)} mm',
            value: p.expandMm.clamp(-0.5, 1.0),
            min: -0.5,
            max: 1.0,
            divisions: 15,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, expandMm: v),
            ),
          ),
          const Divider(height: 16),
          Text(
            s.underlayHeader,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          _SafeSwitchTile(
            title: s.edgeRunUnderlayTitle,
            tooltip: s.edgeRunUnderlayTooltip,
            value: p.edgeRunUnderlay,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, edgeRunUnderlay: v),
              immediate: true,
            ),
          ),
          _SafeSwitchTile(
            title: s.tatamiUnderlayTitle,
            tooltip: s.tatamiUnderlayTooltip,
            value: p.tatamiUnderlay,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, tatamiUnderlay: v),
              immediate: true,
            ),
          ),
          _SafeSwitchTile(
            title: s.underpathTitle,
            tooltip: s.underpathTooltip,
            value: p.underpath,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, underpath: v),
              immediate: true,
            ),
          ),
        ] else if (item.stitchType == StitchType.satinColumn) ...[
          Text(
            s.satinMethodLabel,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (method, label) in <(SatinMethod, String)>[
                (SatinMethod.satin, s.satinMethodSatin),
                (SatinMethod.zigzag, s.satinMethodZigzag),
                (SatinMethod.eStitch, s.satinMethodEStitch),
                (SatinMethod.sStitch, s.satinMethodSStitch),
              ])
                ChoiceChip(
                  showCheckmark: false,
                  label: Text(label, style: const TextStyle(fontSize: 10.5)),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  selected: p.satinMethod == method,
                  visualDensity: VisualDensity.compact,
                  selectedColor: cs.primaryContainer,
                  onSelected: (v) {
                    if (v) {
                      c.updateObjectParams(
                        item.id,
                        copyStitchParams(p, satinMethod: method),
                        immediate: true,
                      );
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: 8),
          _LabeledSlider(
            label: s.satinWidth,
            tooltip: s.satinWidthTooltip,
            valueText: '${p.satinWidthMm.toStringAsFixed(1)} mm',
            value: p.satinWidthMm.clamp(0.6, 8.0),
            min: 0.6,
            max: 8.0,
            divisions: 37,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinWidthMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.satinDensity,
            tooltip: s.satinDensityTooltip,
            valueText: '${p.satinSpacingMm.toStringAsFixed(2)} mm',
            value: p.satinSpacingMm.clamp(0.25, 1.00),
            min: 0.25,
            max: 1.00,
            divisions: 15,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinSpacingMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.pullCompLabel,
            tooltip: s.pullCompTooltip,
            valueText: '${p.satinPullCompMm.toStringAsFixed(2)} mm',
            value: p.satinPullCompMm.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinPullCompMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.pushCompLabel,
            valueText: '${p.satinPushCompMm.toStringAsFixed(2)} mm',
            value: p.satinPushCompMm.clamp(-0.5, 1.0),
            min: -0.5,
            max: 1.0,
            divisions: 15,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinPushCompMm: v),
            ),
          ),
          const Divider(height: 16),
          Text(
            s.underlayHeader,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          _SafeSwitchTile(
            title: s.centerWalkUnderlayTitle,
            tooltip: s.centerWalkUnderlayTooltip,
            value: p.satinCenterWalkUnderlay,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinCenterWalkUnderlay: v),
              immediate: true,
            ),
          ),
          _SafeSwitchTile(
            title: s.satinContourUnderlayTitle,
            value: p.satinContourUnderlay,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinContourUnderlay: v),
              immediate: true,
            ),
          ),
          _SafeSwitchTile(
            title: s.satinZigzagUnderlayTitle,
            value: p.satinZigzagUnderlay,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, satinZigzagUnderlay: v),
              immediate: true,
            ),
          ),
        ] else ...[
          _LabeledSlider(
            label: s.runningLengthLabel,
            valueText: '${p.runningStitchLengthMm.toStringAsFixed(1)} mm',
            value: p.runningStitchLengthMm.clamp(1.0, 6.0),
            min: 1.0,
            max: 6.0,
            divisions: 20,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, runningStitchLengthMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.curveToleranceLabel,
            valueText: '${p.runningStitchToleranceMm.toStringAsFixed(2)} mm',
            value: p.runningStitchToleranceMm.clamp(0.05, 0.50),
            min: 0.05,
            max: 0.50,
            divisions: 9,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, runningStitchToleranceMm: v),
            ),
          ),
          _LabeledSlider(
            label: s.beanRepeatsLabel,
            valueText: '${p.beanRepeats}×',
            value: p.beanRepeats.toDouble().clamp(1.0, 3.0),
            min: 1.0,
            max: 3.0,
            divisions: 2,
            onChanged: (v) => c.updateObjectParams(
              item.id,
              copyStitchParams(p, beanRepeats: v.round()),
              immediate: true,
            ),
          ),
        ],

        _SafeSwitchTile(
          title: s.lockStitchesTitle,
          tooltip: s.lockStitchesTooltip,
          value: p.lockStitches,
          onChanged: (v) => c.updateObjectParams(
            item.id,
            copyStitchParams(p, lockStitches: v),
            immediate: true,
          ),
        ),
        _SafeSwitchTile(
          title: s.objectVisible,
          value: item.visible,
          onChanged: (_) => c.toggleObjectVisibility(item.id),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => c.excludeObjects({item.id}),
          icon: Icon(Icons.delete_outline_rounded, size: 16, color: cs.error),
          label: Text(
            s.deleteExcludeObject,
            style: TextStyle(color: cs.error, fontSize: 12),
          ),
          style: OutlinedButton.styleFrom(
            side: BorderSide(color: cs.error.withValues(alpha: 0.6)),
          ),
        ),
        if (c.excludedCount > 0) ...[
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: c.restoreAllExcluded,
            icon: const Icon(Icons.restore_rounded, size: 16),
            label: Text('${s.restoreDeleted} (${c.excludedCount})'),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Multi-Select Inspector
  // ---------------------------------------------------------------------------

  Widget _buildMultiSelectSection(
    BuildContext context,
    StudioController c,
    List<StudioItem> selected,
    AppStrings s,
  ) {
    final cs = Theme.of(context).colorScheme;
    final commonType = selected.first.stitchType;
    final firstAngle = selected.first.baseObject.params.angleDeg;
    final isMixedAngle = selected.any(
      (i) => (i.baseObject.params.angleDeg - firstAngle).abs() > 0.5,
    );

    return _SectionCard(
      title: s.selectedObjectsTitle.toUpperCase(),
      children: [
        Text(
          s.selectedObjectsCount(selected.length),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 10),
        Text(
          s.stitchTypeLabel,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        _StitchTypePicker(
          selected: commonType,
          strings: s,
          onChanged: c.batchUpdateSelectedStitchType,
        ),
        const SizedBox(height: 10),
        _StitchAngleControl(
          label: s.stitchAngleLabel,
          tooltip: s.stitchAngleTooltip,
          value: firstAngle,
          isMixed: isMixedAngle,
          strings: s,
          onChanged: (v) => c.batchUpdateSelectedAngle(v),
          onPresetSelected: (v) =>
              c.batchUpdateSelectedAngle(v, immediate: true),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final chosen = await showBrotherColorPickerDialog(
              context,
              currentIndex: selected.first.brotherIndex,
            );
            if (chosen != null) {
              c.batchUpdateSelectedColor(chosen);
            }
          },
          icon: const Icon(Icons.palette_outlined, size: 16),
          label: Text(
            s.batchColorLabel,
            style: const TextStyle(fontSize: 12),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: c.excludeSelectedObjects,
          icon: const Icon(Icons.delete_outline_rounded, size: 16),
          label: Text(
            s.deleteSelectedBatch(selected.length),
            style: const TextStyle(fontSize: 12),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          style: FilledButton.styleFrom(
            backgroundColor: cs.error,
            foregroundColor: cs.onError,
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.children,
    this.trailing,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: cs.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 6),
                  Flexible(flex: 0, child: trailing!),
                ],
              ],
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _StitchTypePicker extends StatelessWidget {
  const _StitchTypePicker({
    required this.selected,
    required this.strings,
    required this.onChanged,
  });

  final StitchType selected;
  final AppStrings strings;
  final ValueChanged<StitchType> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final options = <(StitchType, String, String)>[
      (
        StitchType.tatamiFill,
        strings.studioTatamiLabel,
        strings.studioTatamiTooltip,
      ),
      (
        StitchType.tatamiWithOutline,
        strings.studioTatamiOutlineLabel,
        strings.studioTatamiOutlineTooltip,
      ),
      (
        StitchType.satinColumn,
        strings.studioSatinLabel,
        strings.studioSatinTooltip,
      ),
      (
        StitchType.runningStitch,
        strings.studioRunningLabel,
        strings.studioRunningTooltip,
      ),
    ];

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (type, label, tooltip) in options)
          Tooltip(
            message: tooltip,
            child: ChoiceChip(
              showCheckmark: false,
              label: Text(
                label,
                style: const TextStyle(fontSize: 10),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              selected: selected == type,
              visualDensity: VisualDensity.compact,
              selectedColor: cs.primaryContainer,
              onSelected: (v) {
                if (v) onChanged(type);
              },
            ),
          ),
      ],
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.tooltip,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final header = Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          flex: 0,
          child: Text(
            valueText,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tooltip == null
            ? header
            : Tooltip(message: tooltip!, child: header),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions > 0 ? divisions : null,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }
}

/// Stitch angle slider paired with compact one-click preset chips:
/// `0°`, `45°`, `90°`, `135°`. Works for both single- and multi-select.
class _StitchAngleControl extends StatelessWidget {
  const _StitchAngleControl({
    required this.label,
    required this.value,
    required this.strings,
    required this.onChanged,
    required this.onPresetSelected,
    this.tooltip,
    this.isMixed = false,
  });

  static const List<int> _presets = [0, 45, 90, 135];

  final String label;
  final double value;
  final AppStrings strings;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onPresetSelected;
  final String? tooltip;
  final bool isMixed;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final clamped = value.clamp(0.0, 180.0);
    final valueText =
        isMixed ? strings.mixedAngleLabel : '${clamped.round()}°';

    final header = Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          flex: 0,
          child: Text(
            valueText,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    final slider = SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 2.5,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 11),
      ),
      child: Slider(
        value: clamped,
        min: 0.0,
        max: 180.0,
        divisions: 36,
        onChanged: onChanged,
      ),
    );

    Widget presetChip(int deg) {
      final selected = !isMixed && (clamped - deg).abs() < 0.5;
      return Tooltip(
        message: strings.anglePresetTooltip(deg),
        waitDuration: const Duration(milliseconds: 250),
        child: Material(
          color: selected ? cs.primaryContainer : cs.surfaceContainer,
          borderRadius: BorderRadius.circular(5),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('angle_preset_$deg'),
            onTap: () => onPresetSelected(deg.toDouble()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: selected ? cs.primary : cs.outlineVariant,
                ),
              ),
              child: Text(
                '$deg°',
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? cs.onPrimaryContainer
                      : cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tooltip == null
            ? header
            : Tooltip(message: tooltip!, child: header),
        LayoutBuilder(
          builder: (context, constraints) {
            final chips = [for (final deg in _presets) presetChip(deg)];
            if (constraints.maxWidth >= 245) {
              return Row(
                children: [
                  Expanded(child: slider),
                  const SizedBox(width: 4),
                  for (var i = 0; i < chips.length; i++) ...[
                    if (i > 0) const SizedBox(width: 3),
                    chips[i],
                  ],
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                slider,
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: chips,
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _MetricChip extends StatelessWidget {
  const _MetricChip({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: cs.onSurface,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

class _VectorTransformAlignBar extends StatelessWidget {
  const _VectorTransformAlignBar({
    required this.controller,
    required this.strings,
  });

  final StudioController controller;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final alignItems = <(VectorAlignment, IconData, String)>[
      (
        VectorAlignment.left,
        Icons.align_horizontal_left_rounded,
        strings.alignLeftTooltip,
      ),
      (
        VectorAlignment.centerHorizontal,
        Icons.align_horizontal_center_rounded,
        strings.alignCenterHTooltip,
      ),
      (
        VectorAlignment.right,
        Icons.align_horizontal_right_rounded,
        strings.alignRightTooltip,
      ),
      (
        VectorAlignment.top,
        Icons.align_vertical_top_rounded,
        strings.alignTopTooltip,
      ),
      (
        VectorAlignment.centerVertical,
        Icons.align_vertical_center_rounded,
        strings.alignCenterVTooltip,
      ),
      (
        VectorAlignment.bottom,
        Icons.align_vertical_bottom_rounded,
        strings.alignBottomTooltip,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Tooltip(
              message: strings.flipHorizontalTooltip,
              child: OutlinedButton.icon(
                onPressed: () =>
                    controller.flipSelectedObjects(horizontal: true),
                icon: const Icon(Icons.flip_rounded, size: 14),
                label: Text(
                  strings.flipHorizontal,
                  style: const TextStyle(fontSize: 11),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
            Tooltip(
              message: strings.flipVerticalTooltip,
              child: OutlinedButton.icon(
                onPressed: () =>
                    controller.flipSelectedObjects(horizontal: false),
                icon: const Icon(Icons.swap_vert_rounded, size: 14),
                label: Text(
                  strings.flipVertical,
                  style: const TextStyle(fontSize: 11),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final (alignment, icon, tip) in alignItems)
              Tooltip(
                message: tip,
                child: Material(
                  color: cs.surfaceContainer,
                  borderRadius: BorderRadius.circular(6),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => controller.alignSelectedObjects(alignment),
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Icon(icon, size: 15, color: cs.onSurfaceVariant),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _VectorSimplifySection extends StatelessWidget {
  const _VectorSimplifySection({
    required this.toleranceMm,
    required this.enabled,
    required this.strings,
    required this.onToleranceChanged,
    required this.onSimplify,
    this.compact = false,
  });

  final double toleranceMm;
  final bool enabled;
  final AppStrings strings;
  final ValueChanged<double> onToleranceChanged;
  final VoidCallback onSimplify;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final slider = _LabeledSlider(
      label: strings.simplifyToleranceLabel,
      tooltip: strings.simplifyToleranceTooltip,
      valueText: '${toleranceMm.toStringAsFixed(2)} mm',
      value: toleranceMm.clamp(0.05, 2.0),
      min: 0.05,
      max: 2.0,
      divisions: 39,
      onChanged: enabled ? onToleranceChanged : (_) {},
    );

    final button = FilledButton.tonalIcon(
      key: const ValueKey('simplify_path_button'),
      onPressed: enabled ? onSimplify : null,
      icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
      label: Text(
        strings.simplifyPathAction,
        style: TextStyle(fontSize: compact ? 10.5 : 11.5),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: Size(0, compact ? 26 : 30),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact) ...[
          Text(
            strings.simplifyPathHeader,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          slider,
          const SizedBox(height: 4),
          button,
        ] else ...[
          slider,
          button,
        ],
      ],
    );
  }
}

/// Properly wraps [SwitchListTile] inside its own [Material] so ink splashes
/// always render cleanly without Flutter console exceptions.
class _SafeSwitchTile extends StatelessWidget {
  const _SafeSwitchTile({
    required this.title,
    required this.value,
    required this.onChanged,
    this.tooltip,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tile = Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: SwitchListTile(
        dense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        title: Text(
          title,
          style: TextStyle(fontSize: 11, color: cs.onSurface),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        value: value,
        onChanged: onChanged,
        visualDensity: VisualDensity.compact,
      ),
    );
    return tooltip == null ? tile : Tooltip(message: tooltip!, child: tile);
  }
}
