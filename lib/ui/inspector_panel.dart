import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../exporters/brother_palette.dart';
import '../exporters/thread_charts.dart';
import '../l10n/app_strings.dart';
import '../src/rust/geom/boolean.dart';
import '../src/rust/geom/lettering.dart';
import '../src/rust/model/element.dart';
import '../src/rust/trace/vtracer_engine.dart';
import '../studio/fabric_presets.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import '../studio/swatch_library.dart';
import '../studio/system_fonts.dart';
import '../studio/text_lettering.dart';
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
  double _offsetDeltaMm = 2.0;
  bool _offsetKeepOriginal = true;

  Future<void> _runOffset(
    BuildContext context,
    StudioController c,
    AppStrings s,
  ) async {
    final count = await c.offsetSelectedObjects(
      deltaMm: _offsetDeltaMm,
      keepOriginal: _offsetKeepOriginal,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? s.offsetPathSuccessMessage(count)
              : s.offsetPathEmptyMessage,
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _runExpandStroke(
    BuildContext context,
    StudioController c,
    AppStrings s,
  ) async {
    final count = await c.expandSelectedStrokes();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0
              ? s.expandStrokeSuccessMessage(count)
              : s.expandStrokeEmptyMessage,
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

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

  Future<void> _runPathfinder(
    BuildContext context,
    StudioController c,
    PathfinderOpKind op,
    AppStrings s,
  ) async {
    final ok = await c.applyPathfinderOp(op);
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
                        const SizedBox(height: 10),
                        _ThreadChartColorwaysCard(controller: c, strings: s),
                      ] else if (selected.length == 1) ...[
                        if (selected.first.textMeta != null) ...[
                          _TextLetteringSection(
                            controller: c,
                            item: selected.first,
                            strings: s,
                          ),
                          const SizedBox(height: 10),
                        ],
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
                        _FabricPresetCard(
                          activePresetId: c.activeFabricPresetId,
                          selectedOnly: false,
                          enabled: c.activeItems.isNotEmpty && !c.isBusy,
                          strings: s,
                          onSelect: (id) {
                            c.applyFabricPreset(id, selectedOnly: false);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  s.fabricPresetAppliedMessage(
                                    s.fabricPresetLabel(id.name),
                                  ),
                                ),
                                behavior: SnackBarBehavior.floating,
                                duration: const Duration(seconds: 2),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        _ThreadChartColorwaysCard(controller: c, strings: s),
                        const SizedBox(height: 10),
                        _buildDocumentSizingSection(context, c, s),
                      ] else if (selected.length == 1) ...[
                        if (selected.first.textMeta != null) ...[
                          _TextLetteringSection(
                            controller: c,
                            item: selected.first,
                            strings: s,
                          ),
                          const SizedBox(height: 10),
                        ],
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
        const Divider(height: 16),
        _ArtboardsSection(controller: c, strings: s),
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
              final chosen = await showThreadColorPickerDialog(
                context,
                initialBrand: item.threadBrand,
                currentCode: item.effectiveThreadCode,
                currentBrotherIndex: item.brotherIndex,
              );
              if (chosen != null) {
                c.updateObjectThreadSwatch(item.id, chosen);
              }
            },
            child: const SizedBox(width: 24, height: 18),
          ),
        ),
      ),
      children: [
        Text(
          item.threadBrand == ThreadBrand.brother
              ? '#${item.brotherIndex} ${item.brotherName}'
              : '${item.threadBrand.shortLabel} ${item.effectiveThreadCode} · ${item.effectiveThreadName}',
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
        if (item.rectMeta != null) ...[
          const SizedBox(height: 8),
          _LabeledSlider(
            label: s.rectCornerRadiusLabel,
            tooltip: s.rectCornerRadiusTooltip,
            valueText: '${item.rectMeta!.cornerRadiusMm.toStringAsFixed(1)} mm',
            value: item.rectMeta!.cornerRadiusMm
                .clamp(0.0, math.max(0.5, item.rectMeta!.maxCornerRadiusMm)),
            min: 0.0,
            max: math.max(0.5, item.rectMeta!.maxCornerRadiusMm),
            divisions: 40,
            sliderKey: const ValueKey('rect_corner_radius_slider'),
            onChanged: (v) {
              if (!item.locked) {
                c.updateSelectedRectCornerRadius(v, immediate: false);
              }
            },
          ),
        ],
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
          fillBrand: item.threadBrand,
          fillCode: item.effectiveThreadCode,
          fillBrotherIndex: item.brotherIndex,
          fillColorArgb: item.argb,
          fillColorName: item.effectiveThreadName,
          strokeColorIndex: item.strokeColorIndex,
          strokeWidthMm: item.strokeWidthMm,
          onToggleFill: (v) => c.updateObjectFillEnabled(item.id, v),
          onPickFillColor: (chosen) =>
              c.updateObjectThreadSwatch(item.id, chosen),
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
          strokeCap: item.strokeCap,
          strokeJoin: item.strokeJoin,
          strokeAlign: item.strokeAlign,
          strokeDashPattern: item.strokeDashPattern,
          opacity: item.opacity,
          blendMode: item.blendMode,
          onStrokeStyleChanged: ({cap, join, align, dashPattern}) =>
              c.updateObjectStrokeStyle(
            item.id,
            strokeCap: cap,
            strokeJoin: join,
            strokeAlign: align,
            strokeDashPattern: dashPattern,
          ),
          onOpacityChanged: (op) =>
              c.updateObjectOpacity(item.id, op, recordUndo: false),
          onBlendModeChanged: (bm) => c.updateObjectBlendMode(item.id, bm),
        ),
        const Divider(height: 16),
        _GradientEditorCard(
          controller: c,
          item: item,
          strings: s,
          enabled: !item.locked && !c.isBusy,
        ),
        const Divider(height: 16),
        _AppearanceStackCard(
          controller: c,
          item: item,
          strings: s,
          enabled: !item.locked && !c.isBusy,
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
        _VectorOffsetPathSection(
          deltaMm: _offsetDeltaMm,
          keepOriginal: _offsetKeepOriginal,
          enabled: !item.locked && !c.isBusy && item.baseObject.polygons.isNotEmpty,
          strings: s,
          onDeltaChanged: (v) => setState(() => _offsetDeltaMm = v),
          onKeepOriginalChanged: (v) =>
              setState(() => _offsetKeepOriginal = v),
          onApply: () => _runOffset(context, c, s),
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: s.menuExpandStrokeTooltip,
          child: OutlinedButton.icon(
            key: const ValueKey('inspector_expand_stroke_button'),
            onPressed: c.canExpandStrokeSelection && !c.isBusy
                ? () => _runExpandStroke(context, c, s)
                : null,
            icon: const Icon(Icons.border_outer_rounded, size: 14),
            label: Text(
              s.menuExpandStroke,
              style: const TextStyle(fontSize: 11.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
          ),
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
    required ThreadBrand fillBrand,
    required String fillCode,
    required int fillBrotherIndex,
    required int fillColorArgb,
    required String fillColorName,
    required int? strokeColorIndex,
    required double strokeWidthMm,
    required ValueChanged<bool> onToggleFill,
    required ValueChanged<ThreadSwatch> onPickFillColor,
    required ValueChanged<bool> onToggleStroke,
    required ValueChanged<BrotherThreadColor> onPickStrokeColor,
    required ValueChanged<double> onStrokeWidthChanged,
    VectorStrokeCap strokeCap = VectorStrokeCap.round,
    VectorStrokeJoin strokeJoin = VectorStrokeJoin.round,
    VectorStrokeAlign strokeAlign = VectorStrokeAlign.center,
    List<double> strokeDashPattern = const <double>[],
    double opacity = 1.0,
    VectorBlendMode blendMode = VectorBlendMode.normal,
    void Function({
      VectorStrokeCap? cap,
      VectorStrokeJoin? join,
      VectorStrokeAlign? align,
      List<double>? dashPattern,
    })? onStrokeStyleChanged,
    ValueChanged<double>? onOpacityChanged,
    ValueChanged<VectorBlendMode>? onBlendModeChanged,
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
                          final chosen = await showThreadColorPickerDialog(
                            context,
                            initialBrand: fillBrand,
                            currentCode: fillCode,
                            currentBrotherIndex: fillBrotherIndex,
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
          if (onStrokeStyleChanged != null) ...[
            const SizedBox(height: 4),
            Text(
              s.strokeCapLabel,
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 3),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (cap, label) in [
                  (VectorStrokeCap.butt, s.strokeCapButt),
                  (VectorStrokeCap.round, s.strokeCapRound),
                  (VectorStrokeCap.square, s.strokeCapSquare),
                ])
                  ChoiceChip(
                    key: ValueKey('stroke_cap_${cap.name}'),
                    showCheckmark: false,
                    label: Text(label, style: const TextStyle(fontSize: 10)),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    selected: strokeCap == cap,
                    visualDensity: VisualDensity.compact,
                    onSelected: enabled
                        ? (v) {
                            if (v) onStrokeStyleChanged(cap: cap);
                          }
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              s.strokeJoinLabel,
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 3),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (join, label) in [
                  (VectorStrokeJoin.miter, s.strokeJoinMiter),
                  (VectorStrokeJoin.round, s.strokeJoinRound),
                  (VectorStrokeJoin.bevel, s.strokeJoinBevel),
                ])
                  ChoiceChip(
                    key: ValueKey('stroke_join_${join.name}'),
                    showCheckmark: false,
                    label: Text(label, style: const TextStyle(fontSize: 10)),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    selected: strokeJoin == join,
                    visualDensity: VisualDensity.compact,
                    onSelected: enabled
                        ? (v) {
                            if (v) onStrokeStyleChanged(join: join);
                          }
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              s.strokeAlignLabel,
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 3),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (align, label) in [
                  (VectorStrokeAlign.center, s.strokeAlignCenter),
                  (VectorStrokeAlign.inside, s.strokeAlignInside),
                  (VectorStrokeAlign.outside, s.strokeAlignOutside),
                ])
                  ChoiceChip(
                    key: ValueKey('stroke_align_${align.name}'),
                    showCheckmark: false,
                    label: Text(label, style: const TextStyle(fontSize: 10)),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    selected: strokeAlign == align,
                    visualDensity: VisualDensity.compact,
                    onSelected: enabled
                        ? (v) {
                            if (v) onStrokeStyleChanged(align: align);
                          }
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              s.strokeDashLabel,
              style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 3),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final (preset, label) in [
                  (StrokeDashPreset.solid, s.strokeDashSolid),
                  (StrokeDashPreset.dashed, s.strokeDashDashed),
                  (StrokeDashPreset.dotted, s.strokeDashDotted),
                  (StrokeDashPreset.dashDot, s.strokeDashDashDot),
                ])
                  ChoiceChip(
                    key: ValueKey('stroke_dash_${preset.name}'),
                    showCheckmark: false,
                    label: Text(label, style: const TextStyle(fontSize: 10)),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    selected:
                        StrokeDashPreset.fromPattern(strokeDashPattern) ==
                            preset,
                    visualDensity: VisualDensity.compact,
                    onSelected: enabled
                        ? (v) {
                            if (v) {
                              onStrokeStyleChanged(
                                dashPattern: preset.patternMm,
                              );
                            }
                          }
                        : null,
                  ),
              ],
            ),
          ],
        ],
        if (onOpacityChanged != null || onBlendModeChanged != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  s.opacityLabel,
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
              Text(
                '${(opacity * 100).round()}%',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
            ],
          ),
          Slider(
            key: const ValueKey('appearance_opacity_slider'),
            value: opacity.clamp(0.0, 1.0),
            min: 0.0,
            max: 1.0,
            divisions: 100,
            onChangeStart: enabled ? (_) => c.beginAppearanceEdit() : null,
            onChanged: enabled && onOpacityChanged != null
                ? onOpacityChanged
                : null,
            onChangeEnd: enabled ? (_) => c.endAppearanceEdit() : null,
          ),
          if (onBlendModeChanged != null)
            DropdownButtonFormField<VectorBlendMode>(
              key: const ValueKey('appearance_blend_mode_dropdown'),
              initialValue: blendMode,
              isDense: true,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: s.blendModeLabel,
                isDense: true,
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
              ),
              style: TextStyle(fontSize: 11.5, color: cs.onSurface),
              items: [
                for (final bm in VectorBlendMode.values)
                  DropdownMenuItem(
                    value: bm,
                    child: Text(
                      s.blendModeName(bm.name),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: enabled
                  ? (v) {
                      if (v != null) onBlendModeChanged(v);
                    }
                  : null,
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
            Tooltip(
              message: s.booleanExcludeTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('boolean_exclude_button'),
                onPressed: canBool
                    ? () => _runBoolean(context, c, BooleanOpKind.exclude, s)
                    : null,
                icon: const Icon(Icons.difference_outlined, size: 14),
                label: Text(
                  s.booleanExclude,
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
              message: s.pathfinderDivideTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('pathfinder_divide_button'),
                onPressed: canBool
                    ? () =>
                        _runPathfinder(context, c, PathfinderOpKind.divide, s)
                    : null,
                icon: const Icon(Icons.grid_view_rounded, size: 14),
                label: Text(
                  s.pathfinderDivide,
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
              message: s.pathfinderTrimTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('pathfinder_trim_button'),
                onPressed: canBool
                    ? () =>
                        _runPathfinder(context, c, PathfinderOpKind.trim, s)
                    : null,
                icon: const Icon(Icons.layers_clear_outlined, size: 14),
                label: Text(
                  s.pathfinderTrim,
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
              message: s.pathfinderMergeTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('pathfinder_merge_button'),
                onPressed: canBool
                    ? () =>
                        _runPathfinder(context, c, PathfinderOpKind.merge, s)
                    : null,
                icon: const Icon(Icons.merge_type_rounded, size: 14),
                label: Text(
                  s.pathfinderMerge,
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
              message: s.pathfinderCropTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('pathfinder_crop_button'),
                onPressed: canBool
                    ? () =>
                        _runPathfinder(context, c, PathfinderOpKind.crop, s)
                    : null,
                icon: const Icon(Icons.crop_rounded, size: 14),
                label: Text(
                  s.pathfinderCrop,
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
              message: s.pathfinderOutlineTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('pathfinder_outline_button'),
                onPressed: hasUnlocked
                    ? () =>
                        _runPathfinder(context, c, PathfinderOpKind.outline, s)
                    : null,
                icon: const Icon(Icons.border_style_rounded, size: 14),
                label: Text(
                  s.pathfinderOutline,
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
            if (c.canMakeCompoundPath)
              OutlinedButton.icon(
                key: const ValueKey('make_compound_path_button'),
                onPressed: () => c.makeCompoundPath(),
                icon: const Icon(Icons.layers_rounded, size: 14),
                label: Text(
                  s.makeCompoundPath,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                ),
              ),
            if (c.canReleaseCompoundPath)
              OutlinedButton.icon(
                key: const ValueKey('release_compound_path_button'),
                onPressed: () => c.releaseCompoundPath(),
                icon: const Icon(Icons.layers_clear_rounded, size: 14),
                label: Text(
                  s.releaseCompoundPath,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 7),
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
                final chosen = await showThreadColorPickerDialog(
                  context,
                  initialBrand: selected.first.threadBrand,
                  currentCode: selected.first.effectiveThreadCode,
                  currentBrotherIndex: selected.first.brotherIndex,
                );
                if (chosen != null) {
                  c.batchUpdateSelectedThreadSwatch(chosen);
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
        _VectorOffsetPathSection(
          deltaMm: _offsetDeltaMm,
          keepOriginal: _offsetKeepOriginal,
          enabled: hasUnlocked && c.canOffsetSelection,
          strings: s,
          compact: true,
          onDeltaChanged: (v) => setState(() => _offsetDeltaMm = v),
          onKeepOriginalChanged: (v) =>
              setState(() => _offsetKeepOriginal = v),
          onApply: () => _runOffset(context, c, s),
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: s.menuExpandStrokeTooltip,
          child: OutlinedButton.icon(
            key: const ValueKey('inspector_expand_stroke_button'),
            onPressed: c.canExpandStrokeSelection && !c.isBusy
                ? () => _runExpandStroke(context, c, s)
                : null,
            icon: const Icon(Icons.border_outer_rounded, size: 14),
            label: Text(
              s.menuExpandStroke,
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
        ),
        const Divider(height: 12),
        _buildAppearanceSection(
          context,
          c,
          s,
          enabled: hasUnlocked,
          hasFill: selected.first.hasFill,
          fillBrand: selected.first.threadBrand,
          fillCode: selected.first.effectiveThreadCode,
          fillBrotherIndex: selected.first.brotherIndex,
          fillColorArgb: selected.first.argb,
          fillColorName: selected.first.effectiveThreadName,
          strokeColorIndex: selected.first.strokeColorIndex,
          strokeWidthMm: selected.first.strokeWidthMm,
          onToggleFill: c.batchUpdateSelectedFillEnabled,
          onPickFillColor: c.batchUpdateSelectedThreadSwatch,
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
          strokeCap: selected.first.strokeCap,
          strokeJoin: selected.first.strokeJoin,
          strokeAlign: selected.first.strokeAlign,
          strokeDashPattern: selected.first.strokeDashPattern,
          opacity: selected.first.opacity,
          blendMode: selected.first.blendMode,
          onStrokeStyleChanged: ({cap, join, align, dashPattern}) =>
              c.batchUpdateSelectedStrokeStyle(
            strokeCap: cap,
            strokeJoin: join,
            strokeAlign: align,
            strokeDashPattern: dashPattern,
          ),
          onOpacityChanged: (op) =>
              c.batchUpdateSelectedOpacity(op, recordUndo: false),
          onBlendModeChanged: (bm) => c.batchUpdateSelectedBlendMode(bm),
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
              final chosen = await showThreadColorPickerDialog(
                context,
                initialBrand: item.threadBrand,
                currentCode: item.effectiveThreadCode,
                currentBrotherIndex: item.brotherIndex,
              );
              if (chosen != null) {
                c.updateObjectThreadSwatch(item.id, chosen);
              }
            },
            child: const SizedBox(width: 24, height: 18),
          ),
        ),
      ),
      children: [
        Text(
          item.threadBrand == ThreadBrand.brother
              ? '#${item.brotherIndex} ${item.brotherName}'
              : '${item.threadBrand == ThreadBrand.madeiraPolyneon ? 'Madeira' : 'Isacord'} ${item.effectiveThreadCode} · ${item.effectiveThreadName}',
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
        const SizedBox(height: 8),

        // Context-specific stitch parameters (angle presets stay above the fold)
        if (item.stitchType == StitchType.tatamiFill ||
            item.stitchType == StitchType.tatamiWithOutline) ...[
          _StitchAngleControl(
            label: s.stitchAngleLabel,
            tooltip: s.stitchAngleTooltip,
            value: p.angleDeg,
            strings: s,
            onChangeStart: c.beginAngleEdit,
            onChanged: (v) => c.updateObjectAngle(
              item.id,
              v,
              immediate: false,
              recordUndo: false,
            ),
            onChangeEnd: c.endAngleEdit,
            onPresetSelected: (v) => c.updateObjectAngle(
              item.id,
              v,
              immediate: true,
            ),
          ),
          const SizedBox(height: 6),
          Tooltip(
            message: s.convertToSatinTooltip,
            child: FilledButton.tonalIcon(
              key: const ValueKey('convert_to_satin_button'),
              onPressed: item.locked || c.isBusy
                  ? null
                  : () async {
                      final ok = await c.convertSelectedToSatinColumn();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? s.convertToSatinSuccess
                                : s.convertToSatinFailed,
                          ),
                          behavior: SnackBarBehavior.floating,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
              icon: const Icon(Icons.line_weight_rounded, size: 15),
              label: Text(
                s.convertToSatinButton,
                style: const TextStyle(fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(height: 8),
          _FabricPresetChipsInline(
            activePresetId: item.fabricPresetId,
            enabled: !item.locked && !c.isBusy,
            strings: s,
            onSelect: (id) {
              c.applyFabricPreset(id, selectedOnly: true);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    s.fabricPresetAppliedMessage(s.fabricPresetLabel(id.name)),
                  ),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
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
          if (item.baseObject.satinRails != null) ...[
            const SizedBox(height: 6),
            Tooltip(
              message: s.addSatinRungTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('add_satin_rung_button'),
                onPressed: item.locked || c.isBusy
                    ? null
                    : () => c.addSatinAngleRung(item.id),
                icon: const Icon(Icons.add_road_rounded, size: 15),
                label: Text(
                  s.addSatinRungButton,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
          ],
          const SizedBox(height: 8),
          _FabricPresetChipsInline(
            activePresetId: item.fabricPresetId,
            enabled: !item.locked && !c.isBusy,
            strings: s,
            onSelect: (id) {
              c.applyFabricPreset(id, selectedOnly: true);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    s.fabricPresetAppliedMessage(s.fabricPresetLabel(id.name)),
                  ),
                  behavior: SnackBarBehavior.floating,
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
        ] else ...[
          Tooltip(
            message: s.convertToSatinTooltip,
            child: FilledButton.tonalIcon(
              key: const ValueKey('convert_to_satin_button'),
              onPressed: item.locked || c.isBusy
                  ? null
                  : () async {
                      final ok = await c.convertSelectedToSatinColumn();
                      if (!context.mounted) return;
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            ok
                                ? s.convertToSatinSuccess
                                : s.convertToSatinFailed,
                          ),
                          behavior: SnackBarBehavior.floating,
                          duration: const Duration(seconds: 2),
                        ),
                      );
                    },
              icon: const Icon(Icons.line_weight_rounded, size: 15),
              label: Text(
                s.convertToSatinButton,
                style: const TextStyle(fontSize: 11),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
          const SizedBox(height: 8),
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
          onChangeStart: c.beginAngleEdit,
          onChanged: (v) => c.batchUpdateSelectedAngle(
            v,
            immediate: false,
            recordUndo: false,
          ),
          onChangeEnd: c.endAngleEdit,
          onPresetSelected: (v) =>
              c.batchUpdateSelectedAngle(v, immediate: true),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            Tooltip(
              message: s.spreadAnglesTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('spread_angles_button'),
                onPressed: c.isBusy ? null : c.spreadSelectedAngles,
                icon: const Icon(Icons.sync_alt_rounded, size: 14),
                label: Text(
                  s.spreadAnglesButton,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
            Tooltip(
              message: s.convertToSatinTooltip,
              child: FilledButton.tonalIcon(
                key: const ValueKey('convert_to_satin_button'),
                onPressed: c.isBusy
                    ? null
                    : () async {
                        final ok = await c.convertSelectedToSatinColumn();
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              ok
                                  ? s.convertToSatinSuccess
                                  : s.convertToSatinFailed,
                            ),
                            behavior: SnackBarBehavior.floating,
                            duration: const Duration(seconds: 2),
                          ),
                        );
                      },
                icon: const Icon(Icons.line_weight_rounded, size: 14),
                label: Text(
                  s.convertToSatinButton,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _FabricPresetChipsInline(
          activePresetId: null,
          enabled: !c.isBusy,
          strings: s,
          onSelect: (id) {
            c.applyFabricPreset(id, selectedOnly: true);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  s.fabricPresetAppliedMessage(s.fabricPresetLabel(id.name)),
                ),
                behavior: SnackBarBehavior.floating,
                duration: const Duration(seconds: 2),
              ),
            );
          },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () async {
            final chosen = await showThreadColorPickerDialog(
              context,
              initialBrand: selected.first.threadBrand,
              currentCode: selected.first.effectiveThreadCode,
              currentBrotherIndex: selected.first.brotherIndex,
            );
            if (chosen != null) {
              c.batchUpdateSelectedThreadSwatch(chosen);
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
    this.sliderKey,
  });

  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final String? tooltip;
  final Key? sliderKey;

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
            key: sliderKey,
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

/// Stitch angle slider paired with an interactive circular dial and compact
/// one-click preset chips: `0°`, `45°`, `90°`, `135°`.
class _StitchAngleControl extends StatelessWidget {
  const _StitchAngleControl({
    required this.label,
    required this.value,
    required this.strings,
    required this.onChanged,
    required this.onPresetSelected,
    this.onChangeStart,
    this.onChangeEnd,
    this.tooltip,
    this.isMixed = false,
  });

  static const List<int> _presets = [0, 45, 90, 135];

  final String label;
  final double value;
  final AppStrings strings;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onPresetSelected;
  final VoidCallback? onChangeStart;
  final VoidCallback? onChangeEnd;
  final String? tooltip;
  final bool isMixed;

  void _updateFromDial(Offset localPos, double size) {
    final center = Offset(size * 0.5, size * 0.5);
    final d = localPos - center;
    if (d.distance < 3.0) return;
    var deg = math.atan2(d.dy, d.dx) * 180.0 / math.pi;
    if (deg < 0) deg += 180.0;
    if (deg >= 180.0) deg -= 180.0;
    onChanged(deg.roundToDouble().clamp(0.0, 180.0));
  }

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

    final dial = Tooltip(
      message: strings.stitchAngleDialTooltip,
      child: GestureDetector(
        key: const ValueKey('stitch_angle_dial'),
        onPanStart: (d) {
          onChangeStart?.call();
          _updateFromDial(d.localPosition, 34);
        },
        onPanUpdate: (d) => _updateFromDial(d.localPosition, 34),
        onPanEnd: (_) => onChangeEnd?.call(),
        onTapDown: (d) {
          onChangeStart?.call();
          _updateFromDial(d.localPosition, 34);
          onChangeEnd?.call();
        },
        child: CustomPaint(
          size: const Size(34, 34),
          painter: _AngleDialPainter(
            angleDeg: clamped,
            accentColor: cs.primary,
            borderColor: cs.outline,
            bgColor: cs.surfaceContainer,
          ),
        ),
      ),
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
        divisions: 180,
        onChangeStart: onChangeStart == null ? null : (_) => onChangeStart!(),
        onChanged: onChanged,
        onChangeEnd: onChangeEnd == null ? null : (_) => onChangeEnd!(),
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
        const SizedBox(height: 4),
        Row(
          children: [
            dial,
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  slider,
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [for (final deg in _presets) presetChip(deg)],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AngleDialPainter extends CustomPainter {
  const _AngleDialPainter({
    required this.angleDeg,
    required this.accentColor,
    required this.borderColor,
    required this.bgColor,
  });

  final double angleDeg;
  final Color accentColor;
  final Color borderColor;
  final Color bgColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    final r = size.shortestSide * 0.5 - 1.5;
    canvas.drawCircle(center, r, Paint()..color = bgColor);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = borderColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    final rad = angleDeg * math.pi / 180.0;
    final dx = math.cos(rad) * (r - 4.0);
    final dy = math.sin(rad) * (r - 4.0);
    canvas.drawLine(
      Offset(center.dx - dx, center.dy - dy),
      Offset(center.dx + dx, center.dy + dy),
      Paint()
        ..color = accentColor
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(center.dx + dx, center.dy + dy),
      2.6,
      Paint()..color = accentColor,
    );
  }

  @override
  bool shouldRepaint(covariant _AngleDialPainter oldDelegate) =>
      oldDelegate.angleDeg != angleDeg ||
      oldDelegate.accentColor != accentColor;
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

class _VectorTransformAlignBar extends StatefulWidget {
  const _VectorTransformAlignBar({
    required this.controller,
    required this.strings,
  });

  final StudioController controller;
  final AppStrings strings;

  @override
  State<_VectorTransformAlignBar> createState() =>
      _VectorTransformAlignBarState();
}

class _VectorTransformAlignBarState extends State<_VectorTransformAlignBar> {
  double _shearXDeg = 0.0;
  double _shearYDeg = 0.0;
  final TextEditingController _xCtrl = TextEditingController();
  final TextEditingController _yCtrl = TextEditingController();
  final TextEditingController _wCtrl = TextEditingController();
  final TextEditingController _hCtrl = TextEditingController();
  final FocusNode _xFocus = FocusNode();
  final FocusNode _yFocus = FocusNode();
  final FocusNode _wFocus = FocusNode();
  final FocusNode _hFocus = FocusNode();

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    _wCtrl.dispose();
    _hCtrl.dispose();
    _xFocus.dispose();
    _yFocus.dispose();
    _wFocus.dispose();
    _hFocus.dispose();
    super.dispose();
  }

  void _syncBoundsFields(StudioController controller) {
    final sel = controller.selectedItems;
    if (sel.isEmpty) return;
    final b = computeObjectsBounds(
      sel.map((i) => i.baseObject).toList(growable: false),
    );
    final cx = ((b.minX + b.maxX) * 0.5).toStringAsFixed(1);
    final cy = ((b.minY + b.maxY) * 0.5).toStringAsFixed(1);
    final w = math.max(0.0, b.maxX - b.minX).toStringAsFixed(1);
    final h = math.max(0.0, b.maxY - b.minY).toStringAsFixed(1);
    if (!_xFocus.hasFocus && _xCtrl.text != cx) _xCtrl.text = cx;
    if (!_yFocus.hasFocus && _yCtrl.text != cy) _yCtrl.text = cy;
    if (!_wFocus.hasFocus && _wCtrl.text != w) _wCtrl.text = w;
    if (!_hFocus.hasFocus && _hCtrl.text != h) _hCtrl.text = h;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final strings = widget.strings;
    final cs = Theme.of(context).colorScheme;
    _syncBoundsFields(controller);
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
    final canDist = controller.canDistributeSelection;
    final distItems = <(VectorDistribution, IconData, String, String)>[
      (
        VectorDistribution.horizontalCenters,
        Icons.horizontal_distribute_rounded,
        strings.distributeHCentersTooltip,
        'dist_h_centers',
      ),
      (
        VectorDistribution.horizontalSpacing,
        Icons.space_bar_rounded,
        strings.distributeHSpacingTooltip,
        'dist_h_spacing',
      ),
      (
        VectorDistribution.verticalCenters,
        Icons.vertical_distribute_rounded,
        strings.distributeVCentersTooltip,
        'dist_v_centers',
      ),
      (
        VectorDistribution.verticalSpacing,
        Icons.height_rounded,
        strings.distributeVSpacingTooltip,
        'dist_v_spacing',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.numericBoundsHeader,
          style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('obj_bounds_x_field'),
                controller: _xCtrl,
                focusNode: _xFocus,
                keyboardType: const TextInputType.numberWithOptions(
                  signed: true,
                  decimal: true,
                ),
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'X',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (t) {
                  final v = double.tryParse(t.replaceAll(',', '.'));
                  if (v != null) controller.setSelectedObjectBounds(xMm: v);
                },
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                key: const ValueKey('obj_bounds_y_field'),
                controller: _yCtrl,
                focusNode: _yFocus,
                keyboardType: const TextInputType.numberWithOptions(
                  signed: true,
                  decimal: true,
                ),
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'Y',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (t) {
                  final v = double.tryParse(t.replaceAll(',', '.'));
                  if (v != null) controller.setSelectedObjectBounds(yMm: v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('obj_bounds_w_field'),
                controller: _wCtrl,
                focusNode: _wFocus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'W',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (t) {
                  final v = double.tryParse(t.replaceAll(',', '.'));
                  if (v != null) controller.setSelectedObjectBounds(widthMm: v);
                },
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: TextField(
                key: const ValueKey('obj_bounds_h_field'),
                controller: _hCtrl,
                focusNode: _hFocus,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  labelText: 'H',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (t) {
                  final v = double.tryParse(t.replaceAll(',', '.'));
                  if (v != null) controller.setSelectedObjectBounds(heightMm: v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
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
        const SizedBox(height: 6),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final (dist, icon, tip, keyName) in distItems)
              Tooltip(
                message: tip,
                child: Material(
                  color: cs.surfaceContainer,
                  borderRadius: BorderRadius.circular(6),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: ValueKey(keyName),
                    onTap: canDist
                        ? () => controller.distributeSelectedObjects(dist)
                        : null,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: cs.outlineVariant),
                      ),
                      child: Icon(
                        icon,
                        size: 15,
                        color: canDist
                            ? cs.onSurfaceVariant
                            : cs.onSurfaceVariant.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          strings.shearSkewHeader,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: cs.onSurfaceVariant,
          ),
        ),
        _LabeledSlider(
          label: strings.shearXLabel,
          valueText: '${_shearXDeg.round()}°',
          value: _shearXDeg.clamp(-45.0, 45.0),
          min: -45.0,
          max: 45.0,
          divisions: 90,
          onChanged: (v) => setState(() => _shearXDeg = v),
        ),
        _LabeledSlider(
          label: strings.shearYLabel,
          valueText: '${_shearYDeg.round()}°',
          value: _shearYDeg.clamp(-45.0, 45.0),
          min: -45.0,
          max: 45.0,
          divisions: 90,
          onChanged: (v) => setState(() => _shearYDeg = v),
        ),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            FilledButton.tonalIcon(
              key: const ValueKey('shear_apply_button'),
              onPressed: controller.hasUnlockedSelection &&
                      (_shearXDeg.abs() > 0.25 || _shearYDeg.abs() > 0.25)
                  ? () {
                      controller.shearSelectedObjects(
                        shearXDeg: _shearXDeg,
                        shearYDeg: _shearYDeg,
                      );
                      setState(() {
                        _shearXDeg = 0.0;
                        _shearYDeg = 0.0;
                      });
                    }
                  : null,
              icon: const Icon(Icons.transform_rounded, size: 14),
              label: Text(
                strings.shearApplyAction,
                style: const TextStyle(fontSize: 10.5),
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
            Tooltip(
              message: strings.menuTransformAgainTooltip,
              child: OutlinedButton.icon(
                key: const ValueKey('transform_again_button'),
                onPressed: controller.canTransformAgain
                    ? controller.transformAgain
                    : null,
                icon: const Icon(Icons.repeat_rounded, size: 14),
                label: Text(
                  strings.menuTransformAgain,
                  style: const TextStyle(fontSize: 10.5),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 26),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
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

class _VectorOffsetPathSection extends StatelessWidget {
  const _VectorOffsetPathSection({
    required this.deltaMm,
    required this.keepOriginal,
    required this.enabled,
    required this.strings,
    required this.onDeltaChanged,
    required this.onKeepOriginalChanged,
    required this.onApply,
    this.compact = false,
  });

  final double deltaMm;
  final bool keepOriginal;
  final bool enabled;
  final AppStrings strings;
  final ValueChanged<double> onDeltaChanged;
  final ValueChanged<bool> onKeepOriginalChanged;
  final VoidCallback onApply;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final formatted =
        '${deltaMm > 0 ? '+' : ''}${deltaMm.toStringAsFixed(2)} mm';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compact) ...[
          Text(
            strings.offsetPathHeader,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 4),
        ],
        _LabeledSlider(
          label: strings.offsetDistanceLabel,
          tooltip: strings.offsetDistanceTooltip,
          valueText: formatted,
          value: deltaMm.clamp(-10.0, 15.0),
          min: -10.0,
          max: 15.0,
          divisions: 100,
          onChanged: enabled
              ? (v) => onDeltaChanged((v * 4).round() / 4)
              : (_) {},
        ),
        _SafeSwitchTile(
          title: keepOriginal
              ? strings.offsetKeepOriginalLabel
              : strings.offsetReplaceOriginalLabel,
          value: keepOriginal,
          onChanged: enabled ? onKeepOriginalChanged : (_) {},
        ),
        const SizedBox(height: 4),
        FilledButton.tonalIcon(
          key: const ValueKey('inspector_offset_apply_button'),
          onPressed: enabled && deltaMm.abs() >= 0.05 ? onApply : null,
          icon: const Icon(Icons.open_in_full_rounded, size: 14),
          label: Text(
            strings.offsetPathApplyAction,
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
        ),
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

/// Editable Text / Lettering inspector card shown whenever a single object
/// carries [StudioTextMeta].
class _TextLetteringSection extends StatefulWidget {
  const _TextLetteringSection({
    required this.controller,
    required this.item,
    required this.strings,
  });

  final StudioController controller;
  final StudioItem item;
  final AppStrings strings;

  @override
  State<_TextLetteringSection> createState() => _TextLetteringSectionState();
}

class _TextLetteringSectionState extends State<_TextLetteringSection> {
  final TextEditingController _textCtrl = TextEditingController();
  final FocusNode _textFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _syncText();
  }

  @override
  void didUpdateWidget(covariant _TextLetteringSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncText();
  }

  void _syncText() {
    final meta = widget.item.textMeta;
    if (meta != null && !_textFocus.hasFocus && _textCtrl.text != meta.text) {
      _textCtrl.text = meta.text;
    }
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meta = widget.item.textMeta!;
    final c = widget.controller;
    final s = widget.strings;
    final cs = Theme.of(context).colorScheme;
    final enabled = !widget.item.locked && !c.isBusy;

    void apply(StudioTextMeta next, {bool immediate = true}) {
      c.updateObjectTextMeta(widget.item.id, next, immediate: immediate);
    }

    return _SectionCard(
      title: s.textSectionHeader,
      trailing: Tooltip(
        message: s.textConvertToPathsTooltip,
        child: TextButton(
          key: const ValueKey('convert_text_to_paths_btn'),
          onPressed: enabled
              ? () {
                  c.convertTextToPaths(widget.item.id);
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(s.textConvertedMessage),
                      behavior: SnackBarBehavior.floating,
                      duration: const Duration(seconds: 2),
                    ),
                  );
                }
              : null,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          child: Text(
            s.isEs ? 'A trazos' : 'To Paths',
            style: const TextStyle(fontSize: 10.5),
          ),
        ),
      ),
      children: [
        TextField(
          key: const ValueKey('inspector_text_input'),
          controller: _textCtrl,
          focusNode: _textFocus,
          enabled: enabled,
          maxLines: 2,
          minLines: 1,
          style: const TextStyle(fontSize: 12),
          decoration: InputDecoration(
            labelText: s.textInputLabel,
            hintText: s.textInputHint,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (val) {
            if (val.trim().isNotEmpty) {
              apply(meta.copyWith(text: val));
            }
          },
          onChanged: (val) {
            if (val.trim().isNotEmpty) {
              apply(meta.copyWith(text: val), immediate: false);
            }
          },
        ),
        const SizedBox(height: 8),
        Text(
          s.textFontStyleLabel,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final (style, label) in <(TextFontStyle, String)>[
              (TextFontStyle.blockSans, s.textFontBlockSans),
              (TextFontStyle.blockBold, s.textFontBlockBold),
              (TextFontStyle.serif, s.textFontSerif),
            ])
              ChoiceChip(
                showCheckmark: false,
                label: Text(label, style: const TextStyle(fontSize: 10)),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                selected: meta.fontStyle == style,
                visualDensity: VisualDensity.compact,
                selectedColor: cs.primaryContainer,
                onSelected: enabled
                    ? (v) {
                        if (v) apply(meta.copyWith(fontStyle: style));
                      }
                    : null,
              ),
          ],
        ),
        const SizedBox(height: 8),
        _LabeledSlider(
          label: s.textSizeMmLabel,
          valueText: '${meta.fontSizeMm.toStringAsFixed(1)} mm',
          value: meta.fontSizeMm.clamp(4.0, 60.0),
          min: 4.0,
          max: 60.0,
          divisions: 56,
          onChanged: (v) {
            if (enabled) apply(meta.copyWith(fontSizeMm: v), immediate: false);
          },
        ),
        _LabeledSlider(
          label: s.textLetterSpacingLabel,
          valueText: '${meta.letterSpacingMm.toStringAsFixed(1)} mm',
          value: meta.letterSpacingMm.clamp(-1.0, 10.0),
          min: -1.0,
          max: 10.0,
          divisions: 44,
          onChanged: (v) {
            if (enabled) {
              apply(meta.copyWith(letterSpacingMm: v), immediate: false);
            }
          },
        ),
        const SizedBox(height: 4),
        SegmentedButton<TextAlignment>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: [
            ButtonSegment(
              value: TextAlignment.left,
              label: Text(s.textAlignLeft, style: const TextStyle(fontSize: 10)),
            ),
            ButtonSegment(
              value: TextAlignment.center,
              label: Text(s.textAlignCenter, style: const TextStyle(fontSize: 10)),
            ),
            ButtonSegment(
              value: TextAlignment.right,
              label: Text(s.textAlignRight, style: const TextStyle(fontSize: 10)),
            ),
          ],
          selected: {meta.alignment},
          onSelectionChanged: enabled
              ? (set) => apply(meta.copyWith(alignment: set.first))
              : null,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                s.textArcAngleLabel,
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
            if (meta.arcAngleDeg.abs() >= 0.5)
              TextButton(
                onPressed: enabled
                    ? () => apply(meta.copyWith(arcAngleDeg: 0.0))
                    : null,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(
                  s.textStraightButton,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            Text(
              '${meta.arcAngleDeg.round()}°',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: cs.primary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 2.5,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
          ),
          child: Slider(
            value: meta.arcAngleDeg.clamp(-180.0, 180.0),
            min: -180.0,
            max: 180.0,
            divisions: 72,
            onChanged: enabled
                ? (v) => apply(meta.copyWith(arcAngleDeg: v), immediate: false)
                : null,
          ),
        ),
        if (meta.arcAngleDeg.abs() >= 0.5 && meta.pathObjectId == null)
          _LabeledSlider(
            label: s.textArcRadiusLabel,
            valueText: '${meta.arcRadiusMm.round()} mm',
            value: meta.arcRadiusMm.clamp(12.0, 150.0),
            min: 12.0,
            max: 150.0,
            divisions: 69,
            onChanged: (v) {
              if (enabled) {
                apply(meta.copyWith(arcRadiusMm: v), immediate: false);
              }
            },
          ),
        const Divider(height: 14),
        // Text on arbitrary path selector
        DropdownButtonFormField<String?>(
          key: const ValueKey('text_on_path_dropdown'),
          initialValue: c.activeItems.any((i) => i.id == meta.pathObjectId)
              ? meta.pathObjectId
              : null,
          isDense: true,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: s.textOnPathLabel,
            isDense: true,
            border: const OutlineInputBorder(),
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          ),
          style: TextStyle(fontSize: 11, color: cs.onSurface),
          items: [
            DropdownMenuItem<String?>(
              value: null,
              child: Text(s.textOnPathNone, overflow: TextOverflow.ellipsis),
            ),
            for (final candidate in c.activeItems)
              if (candidate.id != widget.item.id &&
                  candidate.baseObject.polygons.isNotEmpty)
                DropdownMenuItem<String?>(
                  value: candidate.id,
                  child: Text(
                    '${candidate.id} · ${candidate.effectiveThreadName}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
          onChanged: enabled
              ? (pid) {
                  if (pid == null) {
                    c.detachTextFromPath(widget.item.id);
                  } else {
                    c.attachTextToPath(widget.item.id, pid);
                  }
                }
              : null,
        ),
        if (meta.pathObjectId != null) ...[
          const SizedBox(height: 6),
          _LabeledSlider(
            label: s.textPathOffsetLabel,
            valueText: '${meta.pathStartOffsetMm.toStringAsFixed(1)} mm',
            value: meta.pathStartOffsetMm.clamp(0.0, 120.0),
            min: 0.0,
            max: 120.0,
            divisions: 120,
            onChanged: (v) {
              if (enabled) {
                apply(meta.copyWith(pathStartOffsetMm: v), immediate: false);
              }
            },
          ),
          _SafeSwitchTile(
            title: s.textPathFlipLabel,
            value: meta.flipPathSide,
            onChanged: (v) {
              if (enabled) apply(meta.copyWith(flipPathSide: v));
            },
          ),
        ],
        const SizedBox(height: 6),
        // Custom .TTF / .OTF font picker
        OutlinedButton.icon(
          key: const ValueKey('load_custom_ttf_font_btn'),
          onPressed: enabled
              ? () async {
                  final files = await FilePicker.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: const ['ttf', 'otf'],
                    dialogTitle: s.textCustomFontLabel,
                  );
                  if (files.isEmpty) {
                    // Also allow quick check of discovered system fonts if user cancelled? No.
                    return;
                  }
                  final f = files.first;
                  final bytes = await f.readAsBytes();
                  final baseName =
                      f.name.replaceAll(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '');
                  final ok = c.loadCustomFontBytes(bytes, baseName, path: f.path);
                  if (!context.mounted) return;
                  if (ok) {
                    apply(
                      meta.copyWith(
                        customFontName: baseName,
                        customFontPath: f.path,
                      ),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(s.textFontLoadedMessage(baseName)),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  } else {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(s.textFontUnsupportedMessage),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }
              : null,
          icon: const Icon(Icons.font_download_outlined, size: 14),
          label: Text(
            meta.customFontName != null
                ? '${s.textCustomFontLabel}: ${meta.customFontName}'
                : s.textLoadFontButton,
            style: const TextStyle(fontSize: 10.5),
            overflow: TextOverflow.ellipsis,
          ),
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
        if (meta.customFontName != null)
          TextButton(
            onPressed: enabled
                ? () => apply(
                      meta.copyWith(
                        customFontName: null,
                        customFontPath: null,
                      ),
                    )
                : null,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              s.textBuiltInFontOption,
              style: const TextStyle(fontSize: 10),
            ),
          ),
        FutureBuilder<List<SystemFontEntry>>(
          future: discoverSystemFonts(),
          builder: (context, snap) {
            final fonts = snap.data ?? const <SystemFontEntry>[];
            if (fonts.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 4),
              child: DropdownButtonFormField<String?>(
                initialValue: fonts.any((f) => f.name == meta.customFontName)
                    ? meta.customFontName
                    : null,
                isDense: true,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: s.textCustomFontLabel,
                  isDense: true,
                  border: const OutlineInputBorder(),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                style: TextStyle(fontSize: 11, color: cs.onSurface),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(s.textBuiltInFontOption,
                        overflow: TextOverflow.ellipsis),
                  ),
                  for (final sf in fonts.take(40))
                    DropdownMenuItem<String?>(
                      value: sf.name,
                      child: Text(sf.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: enabled
                    ? (name) async {
                        if (name == null) {
                          apply(
                            meta.copyWith(
                              customFontName: null,
                              customFontPath: null,
                            ),
                          );
                          return;
                        }
                        final sf = fonts.firstWhere((f) => f.name == name);
                        final bytes = await readSystemFontBytes(sf.path);
                        if (bytes != null &&
                            c.loadCustomFontBytes(bytes, sf.name,
                                path: sf.path)) {
                          apply(
                            meta.copyWith(
                              customFontName: sf.name,
                              customFontPath: sf.path,
                            ),
                          );
                        }
                      }
                    : null,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _FabricPresetChipsInline extends StatelessWidget {
  const _FabricPresetChipsInline({
    required this.activePresetId,
    required this.enabled,
    required this.strings,
    required this.onSelect,
  });

  final FabricPresetId? activePresetId;
  final bool enabled;
  final AppStrings strings;
  final ValueChanged<FabricPresetId> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.fabricPresetHeader,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Wrap(
          key: const ValueKey('fabric_preset_selector'),
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final preset in FabricPresets.all)
              Tooltip(
                message: strings.fabricPresetTooltip(preset.id.name),
                child: ChoiceChip(
                  key: ValueKey('fabric_preset_${preset.id.name}'),
                  showCheckmark: false,
                  label: Text(
                    strings.fabricPresetLabel(preset.id.name),
                    style: const TextStyle(fontSize: 10),
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                  selected: activePresetId == preset.id,
                  visualDensity: VisualDensity.compact,
                  selectedColor: cs.primaryContainer,
                  onSelected: enabled
                      ? (v) {
                          if (v) onSelect(preset.id);
                        }
                      : null,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _FabricPresetCard extends StatelessWidget {
  const _FabricPresetCard({
    required this.activePresetId,
    required this.selectedOnly,
    required this.enabled,
    required this.strings,
    required this.onSelect,
  });

  final FabricPresetId? activePresetId;
  final bool selectedOnly;
  final bool enabled;
  final AppStrings strings;
  final ValueChanged<FabricPresetId> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return _SectionCard(
      title: strings.fabricPresetHeader,
      children: [
        _FabricPresetChipsInline(
          activePresetId: activePresetId,
          enabled: enabled,
          strings: strings,
          onSelect: onSelect,
        ),
        const SizedBox(height: 6),
        Text(
          strings.fabricPresetNote,
          style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ThreadChartColorwaysCard extends StatelessWidget {
  const _ThreadChartColorwaysCard({
    required this.controller,
    required this.strings,
  });

  final StudioController controller;
  final AppStrings strings;

  Future<void> _promptSaveColorway(BuildContext context) async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(strings.saveColorwayDialogTitle),
        content: TextField(
          key: const ValueKey('colorway_name_input'),
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: strings.colorwayNameHint,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(strings.actionCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text),
            child: Text(strings.actionSave),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name != null && name.trim().isNotEmpty) {
      controller.saveCurrentAsColorway(name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final s = strings;
    final cs = Theme.of(context).colorScheme;

    return _SectionCard(
      title: s.threadChartHeader,
      children: [
        Text(
          s.threadBrandLabel,
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final brand in ThreadBrand.values)
              ChoiceChip(
                key: ValueKey('chart_brand_${brand.name}'),
                showCheckmark: false,
                label: Text(
                  brand.shortLabel,
                  style: const TextStyle(fontSize: 10),
                ),
                labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                selected: c.activeThreadBrand == brand,
                visualDensity: VisualDensity.compact,
                selectedColor: cs.primaryContainer,
                onSelected: (v) {
                  if (v) c.setActiveThreadBrand(brand, convertExisting: false);
                },
              ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          s.threadDeltaENote,
          style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Tooltip(
          message: s.threadConvertPaletteTooltip,
          child: OutlinedButton.icon(
            key: const ValueKey('convert_thread_palette_button'),
            onPressed: c.activeItems.isEmpty || c.isBusy
                ? null
                : () => c.setActiveThreadBrand(
                      c.activeThreadBrand,
                      convertExisting: true,
                    ),
            icon: const Icon(Icons.palette_outlined, size: 14),
            label: Text(
              s.threadConvertPaletteAction,
              style: const TextStyle(fontSize: 10.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
        const Divider(height: 16),
        Text(
          s.colorwaysHeader,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        if (c.colorways.isEmpty)
          Text(
            s.colorwayEmptyHint,
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          )
        else
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final cw in c.colorways)
                InputChip(
                  key: ValueKey('colorway_chip_${cw.id}'),
                  label: Text(cw.name, style: const TextStyle(fontSize: 10.5)),
                  selected: c.activeColorwayId == cw.id,
                  visualDensity: VisualDensity.compact,
                  selectedColor: cs.primaryContainer,
                  deleteButtonTooltipMessage: s.colorwayDeleteTooltip,
                  onPressed: () {
                    c.applyColorway(cw.id);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(s.colorwayAppliedMessage(cw.name)),
                        behavior: SnackBarBehavior.floating,
                        duration: const Duration(seconds: 2),
                      ),
                    );
                  },
                  onDeleted: () => c.deleteColorway(cw.id),
                ),
            ],
          ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            FilledButton.tonalIcon(
              key: const ValueKey('save_colorway_button'),
              onPressed: c.activeItems.isEmpty
                  ? null
                  : () => _promptSaveColorway(context),
              icon: const Icon(Icons.add_rounded, size: 14),
              label: Text(
                s.saveColorwayButton,
                style: const TextStyle(fontSize: 10.5),
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            Tooltip(
              message: s.colorwayLightGarmentTooltip,
              child: OutlinedButton(
                key: const ValueKey('colorway_light_garment'),
                onPressed: c.activeItems.isEmpty
                    ? null
                    : () => c.createGarmentColorway(
                          darkGarment: false,
                          name: s.colorwayLightGarment,
                        ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  s.colorwayLightGarment,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
            Tooltip(
              message: s.colorwayDarkGarmentTooltip,
              child: OutlinedButton(
                key: const ValueKey('colorway_dark_garment'),
                onPressed: c.activeItems.isEmpty
                    ? null
                    : () => c.createGarmentColorway(
                          darkGarment: true,
                          name: s.colorwayDarkGarment,
                        ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                child: Text(
                  s.colorwayDarkGarment,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
          ],
        ),
        const Divider(height: 16),
        _DocumentSwatchesSection(controller: c, strings: s),
      ],
    );
  }
}

class _ArtboardsSection extends StatelessWidget {
  const _ArtboardsSection({
    required this.controller,
    required this.strings,
  });

  final StudioController controller;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final artboards = controller.artboards;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 2,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              strings.artboardsHeader,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
            TextButton(
              key: const ValueKey('add_artboard_btn'),
              onPressed: () => controller.addArtboard(),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              ),
              child: Text(
                strings.addArtboardButton,
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ],
        ),
        if (artboards.isEmpty)
          Text(
            strings.artboardEmptyHint,
            style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant),
          )
        else
          for (final ab in artboards)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: InkWell(
                key: ValueKey('artboard_row_${ab.id}'),
                onTap: () => controller.selectArtboard(ab.id),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: controller.activeArtboardId == ab.id
                        ? cs.primaryContainer.withValues(alpha: 0.65)
                        : cs.surface,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: controller.activeArtboardId == ab.id
                          ? cs.primary
                          : cs.outlineVariant,
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${ab.name} (${ab.widthMm.round()}×${ab.heightMm.round()})',
                          style: const TextStyle(fontSize: 10.5),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (artboards.length > 1)
                        IconButton(
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 13,
                            color: cs.error,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 20,
                            minHeight: 20,
                          ),
                          onPressed: () => controller.deleteArtboard(ab.id),
                        ),
                    ],
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _GradientEditorCard extends StatelessWidget {
  const _GradientEditorCard({
    required this.controller,
    required this.item,
    required this.strings,
    required this.enabled,
  });

  final StudioController controller;
  final StudioItem item;
  final AppStrings strings;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final grad = item.fillGradient;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                strings.gradientHeader,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
            ),
            Switch(
              key: const ValueKey('gradient_enable_toggle'),
              value: grad != null,
              onChanged: enabled
                  ? (on) {
                      if (on) {
                        final c1 = item.argb;
                        final c2 = BrotherPalette.byIndex(29).argb;
                        controller.setObjectGradient(
                          item.id,
                          VectorGradient(
                            type: VectorGradientType.linear,
                            angleDeg: 0.0,
                            stops: [
                              GradientStop(
                                offset: 0.0,
                                argb: c1,
                                brotherIndex: item.brotherIndex,
                              ),
                              GradientStop(
                                offset: 1.0,
                                argb: c2,
                                brotherIndex: 29,
                              ),
                            ],
                          ),
                        );
                      } else {
                        controller.setObjectGradient(item.id, null);
                      }
                    }
                  : null,
            ),
          ],
        ),
        if (grad != null) ...[
          const SizedBox(height: 4),
          SegmentedButton<VectorGradientType>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: [
              ButtonSegment(
                value: VectorGradientType.linear,
                label: Text(
                  strings.gradientLinear,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
              ButtonSegment(
                value: VectorGradientType.radial,
                label: Text(
                  strings.gradientRadial,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ],
            selected: {grad.type},
            onSelectionChanged: enabled
                ? (set) => controller.setObjectGradient(
                      item.id,
                      grad.copyWith(type: set.first),
                    )
                : null,
          ),
          const SizedBox(height: 4),
          if (grad.type == VectorGradientType.linear)
            _LabeledSlider(
              label: strings.gradientAngleLabel,
              valueText: '${grad.angleDeg.round()}°',
              value: grad.angleDeg.clamp(0.0, 360.0),
              min: 0.0,
              max: 360.0,
              divisions: 72,
              onChanged: (v) {
                if (enabled) {
                  controller.setObjectGradient(
                    item.id,
                    grad.copyWith(angleDeg: v),
                    recordUndo: false,
                  );
                }
              },
            )
          else
            _LabeledSlider(
              label: strings.gradientRadiusLabel,
              valueText: '${(grad.radius * 100).round()}%',
              value: grad.radius.clamp(0.1, 1.5),
              min: 0.1,
              max: 1.5,
              divisions: 28,
              onChanged: (v) {
                if (enabled) {
                  controller.setObjectGradient(
                    item.id,
                    grad.copyWith(radius: v),
                    recordUndo: false,
                  );
                }
              },
            ),
          const SizedBox(height: 4),
          for (var i = 0; i < grad.stops.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Material(
                    color: Color(grad.stops[i].argb),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(4),
                      side: BorderSide(color: cs.outline),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: !enabled
                          ? null
                          : () async {
                              final chosen = await showBrotherColorPickerDialog(
                                context,
                                currentIndex: grad.stops[i].brotherIndex,
                              );
                              if (chosen != null) {
                                controller.updateGradientStop(
                                  item.id,
                                  i,
                                  grad.stops[i].copyWith(
                                    argb: chosen.argb,
                                    brotherIndex: chosen.index,
                                  ),
                                );
                              }
                            },
                      child: const SizedBox(width: 22, height: 18),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Slider(
                      value: grad.stops[i].offset.clamp(0.0, 1.0),
                      min: 0.0,
                      max: 1.0,
                      divisions: 20,
                      onChanged: enabled
                          ? (v) => controller.updateGradientStop(
                                item.id,
                                i,
                                grad.stops[i].copyWith(offset: v),
                                recordUndo: false,
                              )
                          : null,
                    ),
                  ),
                  Text(
                    '${(grad.stops[i].offset * 100).round()}%',
                    style: const TextStyle(fontSize: 10),
                  ),
                  if (grad.stops.length > 2)
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 14),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 22,
                      ),
                      onPressed: enabled
                          ? () => controller.removeGradientStop(item.id, i)
                          : null,
                    ),
                ],
              ),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('gradient_add_stop_btn'),
                onPressed: enabled
                    ? () => controller.addGradientStop(item.id, offset: 0.5)
                    : null,
                icon: const Icon(Icons.add_rounded, size: 13),
                label: Text(
                  strings.gradientAddStop,
                  style: const TextStyle(fontSize: 10),
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
              FilledButton.tonalIcon(
                key: const ValueKey('gradient_quantize_btn'),
                onPressed: enabled
                    ? () => controller.quantizeGradientToStitchBands(
                          item.id,
                          bands: 3,
                        )
                    : null,
                icon: const Icon(Icons.gradient_rounded, size: 13),
                label: Text(
                  strings.gradientQuantizeButton,
                  style: const TextStyle(fontSize: 10),
                ),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _AppearanceStackCard extends StatelessWidget {
  const _AppearanceStackCard({
    required this.controller,
    required this.item,
    required this.strings,
    required this.enabled,
  });

  final StudioController controller;
  final StudioItem item;
  final AppStrings strings;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final stack = item.appearanceStack;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              strings.appearanceStackHeader,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: cs.onSurface,
              ),
            ),
            Wrap(
              spacing: 4,
              runSpacing: 2,
              children: [
                TextButton(
                  key: const ValueKey('appearance_add_fill_btn'),
                  onPressed: enabled
                      ? () => controller.addAppearanceEntry(
                            item.id,
                            AppearanceEntryKind.fill,
                          )
                      : null,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  ),
                  child: Text(
                    strings.appearanceAddFill,
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
                TextButton(
                  key: const ValueKey('appearance_add_stroke_btn'),
                  onPressed: enabled
                      ? () => controller.addAppearanceEntry(
                            item.id,
                            AppearanceEntryKind.stroke,
                          )
                      : null,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  ),
                  child: Text(
                    strings.appearanceAddStroke,
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (stack.isEmpty)
          Text(
            strings.appearanceStackEmptyHint,
            style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant),
          )
        else
          for (var i = 0; i < stack.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: cs.outlineVariant),
                ),
                child: Row(
                  children: [
                    Material(
                      color: Color(stack[i].colorArgb),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(3),
                        side: BorderSide(color: cs.outline),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: !enabled
                            ? null
                            : () async {
                                final chosen =
                                    await showBrotherColorPickerDialog(
                                  context,
                                  currentIndex: stack[i].brotherIndex,
                                );
                                if (chosen != null) {
                                  controller.updateAppearanceEntry(
                                    item.id,
                                    stack[i].copyWith(
                                      colorArgb: chosen.argb,
                                      brotherIndex: chosen.index,
                                    ),
                                  );
                                }
                              },
                        child: const SizedBox(width: 16, height: 16),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        stack[i].kind == AppearanceEntryKind.fill
                            ? '${strings.appearanceFillLabel} #${stack[i].brotherIndex}'
                            : '${strings.appearanceStrokeLabel} ${stack[i].strokeWidthMm.toStringAsFixed(1)}mm',
                        style: const TextStyle(fontSize: 10.5),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_upward_rounded, size: 13),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 20, minHeight: 20),
                      onPressed: enabled && i > 0
                          ? () => controller.reorderAppearanceEntry(
                                item.id,
                                i,
                                i - 1,
                              )
                          : null,
                    ),
                    IconButton(
                      icon: const Icon(Icons.arrow_downward_rounded, size: 13),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 20, minHeight: 20),
                      onPressed: enabled && i < stack.length - 1
                          ? () => controller.reorderAppearanceEntry(
                                item.id,
                                i,
                                i + 1,
                              )
                          : null,
                    ),
                    IconButton(
                      icon: Icon(
                        stack[i].visible
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 13,
                      ),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 20, minHeight: 20),
                      onPressed: enabled
                          ? () => controller.toggleAppearanceEntryVisibility(
                                item.id,
                                stack[i].id,
                              )
                          : null,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 13,
                        color: cs.error,
                      ),
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 20, minHeight: 20),
                      onPressed: enabled
                          ? () => controller.removeAppearanceEntry(
                                item.id,
                                stack[i].id,
                              )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _DocumentSwatchesSection extends StatelessWidget {
  const _DocumentSwatchesSection({
    required this.controller,
    required this.strings,
  });

  final StudioController controller;
  final AppStrings strings;

  Future<void> _addOrEditSwatch(
    BuildContext context, {
    DocumentSwatch? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    var isGlobal = existing?.isGlobal ?? true;
    var brotherIdx = existing?.resolvedBrotherIndex ??
        (controller.singleSelectedItem?.brotherIndex ?? 5);
    var r = existing?.r ?? BrotherPalette.byIndex(brotherIdx).r;
    var g = existing?.g ?? BrotherPalette.byIndex(brotherIdx).g;
    var b = existing?.b ?? BrotherPalette.byIndex(brotherIdx).b;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(strings.documentSwatchesHeader),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: strings.swatchNameLabel,
                    isDense: true,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Material(
                      color: Color.fromARGB(255, r, g, b),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                        side: BorderSide(
                          color: Theme.of(ctx).colorScheme.outline,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () async {
                          final picked = await showBrotherColorPickerDialog(
                            ctx,
                            currentIndex: brotherIdx,
                          );
                          if (picked != null) {
                            setDialogState(() {
                              brotherIdx = picked.index;
                              r = picked.r;
                              g = picked.g;
                              b = picked.b;
                            });
                          }
                        },
                        child: const SizedBox(width: 44, height: 28),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '#$brotherIdx · RGB($r, $g, $b)',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(
                    strings.swatchGlobalToggle,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  value: isGlobal,
                  onChanged: (v) => setDialogState(() => isGlobal = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(strings.actionCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(strings.actionSave),
            ),
          ],
        ),
      ),
    );
    final name = nameCtrl.text;
    nameCtrl.dispose();
    if (confirmed != true) return;
    if (existing == null) {
      controller.addDocumentSwatch(
        name: name,
        r: r,
        g: g,
        b: b,
        isGlobal: isGlobal,
      );
    } else {
      await controller.updateDocumentSwatch(
        existing.id,
        name: name,
        r: r,
        g: g,
        b: b,
        isGlobal: isGlobal,
      );
    }
  }

  Future<void> _importPalette(BuildContext context) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['gpl', 'ase'],
      dialogTitle: strings.importPaletteButton,
    );
    if (files.isEmpty) return;
    final f = files.first;
    final bytes = await f.readAsBytes();
    final count = controller.importPaletteBytes(bytes, fileName: f.name);
    if (context.mounted && count > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.paletteImportedMessage(count)),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _exportGpl(BuildContext context) async {
    final text = controller.exportPaletteGpl();
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export .GPL Palette',
      fileName: '${controller.designLabel.toLowerCase()}.gpl',
      bytes: Uint8List.fromList(utf8.encode(text)),
    );
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.paletteExportedMessage),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _exportAse(BuildContext context) async {
    final bytes = controller.exportPaletteAse();
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Export .ASE Palette',
      fileName: '${controller.designLabel.toLowerCase()}.ase',
      bytes: bytes,
    );
    if (saved != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(strings.paletteExportedMessage),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final swatches = controller.documentSwatches;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          strings.documentSwatchesHeader,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: cs.onSurface,
          ),
        ),
        const SizedBox(height: 4),
        if (swatches.isEmpty)
          Text(
            strings.swatchesEmptyHint,
            style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
          )
        else
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final sw in swatches)
                InputChip(
                  key: ValueKey('doc_swatch_${sw.id}'),
                  avatar: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: Color(sw.argb),
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.outline, width: 0.8),
                    ),
                  ),
                  label: Text(
                    sw.isGlobal ? '${sw.name} ★' : sw.name,
                    style: const TextStyle(fontSize: 10),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    if (controller.selectedObjectIds.isNotEmpty) {
                      controller.applyDocumentSwatchToSelection(sw.id);
                    } else {
                      _addOrEditSwatch(context, existing: sw);
                    }
                  },
                  onDeleted: () => controller.deleteDocumentSwatch(sw.id),
                ),
            ],
          ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 4,
          children: [
            FilledButton.tonalIcon(
              key: const ValueKey('add_doc_swatch_btn'),
              onPressed: () => _addOrEditSwatch(context),
              icon: const Icon(Icons.add_rounded, size: 13),
              label: Text(
                strings.addSwatchButton,
                style: const TextStyle(fontSize: 10),
              ),
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
            OutlinedButton(
              key: const ValueKey('import_palette_btn'),
              onPressed: () => _importPalette(context),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: Text(
                strings.importPaletteButton,
                style: const TextStyle(fontSize: 10),
              ),
            ),
            OutlinedButton(
              onPressed: swatches.isEmpty ? null : () => _exportGpl(context),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: Text(
                strings.exportGplButton,
                style: const TextStyle(fontSize: 10),
              ),
            ),
            OutlinedButton(
              onPressed: swatches.isEmpty ? null : () => _exportAse(context),
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: Text(
                strings.exportAseButton,
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
