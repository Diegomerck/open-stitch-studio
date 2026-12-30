import 'package:flutter/material.dart';

import '../exporters/brother_palette.dart';
import '../models/design.dart';
import '../models/stitch_object.dart';
import '../pipeline/color_quantizer.dart';

/// Workflow stages of the v0.1 Open Stitch Studio digitizer.
enum WorkflowStep {
  importImage,
  cleanColors,
  generateStitches,
  previewExport,
}

/// Right-hand inspector panel presenting controls for the active workflow step.
class PropertiesPanel extends StatelessWidget {
  const PropertiesPanel({
    super.key,
    required this.step,
    required this.isBusy,
    required this.sourceFileName,
    required this.imageWidth,
    required this.imageHeight,
    required this.colorCount,
    required this.despeckle,
    required this.snapDarkestToBlack,
    required this.outlineBoost,
    required this.quantizedResult,
    required this.targetWidthMm,
    required this.globalFillType,
    required this.autoDetectThinOutlines,
    required this.edgeRunUnderlay,
    required this.centerWalkUnderlay,
    required this.densityMm,
    required this.stitchLengthMm,
    required this.satinWidthMm,
    required this.satinDensityMm,
    required this.simplifyTolerancePx,
    required this.pullCompensationMm,
    required this.minRegionPercent,
    required this.designName,
    required this.design,
    required this.selectedRegionId,
    required this.onPickImage,
    required this.onLoadSample,
    required this.onColorCountChanged,
    required this.onDespeckleChanged,
    required this.onSnapDarkestToBlackChanged,
    required this.onOutlineBoostChanged,
    required this.onProceedToStitches,
    required this.onTargetWidthChanged,
    required this.onGlobalFillTypeChanged,
    required this.onAutoDetectThinOutlinesChanged,
    required this.onEdgeRunUnderlayChanged,
    required this.onCenterWalkUnderlayChanged,
    required this.onDensityChanged,
    required this.onStitchLengthChanged,
    required this.onSatinWidthChanged,
    required this.onSatinDensityChanged,
    required this.onSimplifyToleranceChanged,
    required this.onPullCompensationChanged,
    required this.onMinRegionPercentChanged,
    required this.onGenerateStitches,
    required this.onDesignNameChanged,
    required this.onToggleLayerVisibility,
    required this.onChangeLayerFillType,
    required this.onChangeLayerAngle,
    required this.onChangeLayerSatinWidth,
    required this.onChangeLayerSatinDensity,
    required this.onChangeLayerCenterWalkUnderlay,
    required this.onResetAutoOffsetAngles,
    required this.onClearSelection,
    required this.onUpdateRegionOverride,
    required this.onResetRegionOverride,
    required this.onExportPes,
  });

  final WorkflowStep step;
  final bool isBusy;

  // Step 1
  final String? sourceFileName;
  final int? imageWidth;
  final int? imageHeight;

  // Step 2
  final int colorCount;
  final bool despeckle;
  final bool snapDarkestToBlack;
  final bool outlineBoost;
  final QuantizedImageResult? quantizedResult;

  // Step 3
  final double targetWidthMm;
  final StitchFillType globalFillType;
  final bool autoDetectThinOutlines;
  final bool edgeRunUnderlay;
  final bool centerWalkUnderlay;
  final double densityMm;
  final double stitchLengthMm;
  final double satinWidthMm;
  final double satinDensityMm;
  final double simplifyTolerancePx;
  final double pullCompensationMm;
  final double minRegionPercent;

  // Step 4
  final String designName;
  final EmbroideryDesign? design;
  final String? selectedRegionId;

  // Callbacks
  final VoidCallback onPickImage;
  final VoidCallback onLoadSample;
  final ValueChanged<int> onColorCountChanged;
  final ValueChanged<bool> onDespeckleChanged;
  final ValueChanged<bool> onSnapDarkestToBlackChanged;
  final ValueChanged<bool> onOutlineBoostChanged;
  final VoidCallback onProceedToStitches;
  final ValueChanged<double> onTargetWidthChanged;
  final ValueChanged<StitchFillType> onGlobalFillTypeChanged;
  final ValueChanged<bool> onAutoDetectThinOutlinesChanged;
  final ValueChanged<bool> onEdgeRunUnderlayChanged;
  final ValueChanged<bool> onCenterWalkUnderlayChanged;
  final ValueChanged<double> onDensityChanged;
  final ValueChanged<double> onStitchLengthChanged;
  final ValueChanged<double> onSatinWidthChanged;
  final ValueChanged<double> onSatinDensityChanged;
  final ValueChanged<double> onSimplifyToleranceChanged;
  final ValueChanged<double> onPullCompensationChanged;
  final ValueChanged<double> onMinRegionPercentChanged;
  final VoidCallback onGenerateStitches;
  final ValueChanged<String> onDesignNameChanged;
  final void Function(String layerId, bool visible) onToggleLayerVisibility;
  final void Function(String layerId, StitchFillType fillType)
      onChangeLayerFillType;
  final void Function(String layerId, double angleDeg) onChangeLayerAngle;
  final void Function(String layerId, double widthMm) onChangeLayerSatinWidth;
  final void Function(String layerId, double densityMm)
      onChangeLayerSatinDensity;
  final void Function(String layerId, bool enabled)
      onChangeLayerCenterWalkUnderlay;
  final VoidCallback onResetAutoOffsetAngles;
  final VoidCallback onClearSelection;
  final void Function(
    String layerId,
    String regionId,
    StitchRegionOverride override,
  ) onUpdateRegionOverride;
  final void Function(String layerId, String regionId) onResetRegionOverride;
  final VoidCallback onExportPes;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.35),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _StepTitle(step: step),
            const SizedBox(height: 16),
            switch (step) {
              WorkflowStep.importImage => _buildImportSection(context),
              WorkflowStep.cleanColors => _buildCleanColorsSection(context),
              WorkflowStep.generateStitches =>
                _buildGenerateStitchesSection(context),
              WorkflowStep.previewExport => _buildPreviewExportSection(context),
            },
          ],
        ),
      ),
    );
  }

  Widget _buildImportSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Select a PNG or JPG image from disk to digitize offline using 100% pure Dart.',
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: isBusy ? null : onPickImage,
          icon: const Icon(Icons.upload_file_rounded),
          label: const Text('Pick PNG / JPG Image'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: isBusy ? null : onLoadSample,
          icon: const Icon(Icons.auto_awesome_rounded),
          label: const Text('Load Built-in Sample'),
        ),
        if (sourceFileName != null) ...[
          const SizedBox(height: 20),
          _InfoCard(
            title: 'Loaded Image',
            rows: [
              ('File', sourceFileName!),
              if (imageWidth != null && imageHeight != null)
                ('Dimensions', '$imageWidth × $imageHeight px'),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCleanColorsSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final quantized = quantizedResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SliderRow(
          label: 'Solid Color Count (N)',
          valueLabel: '$colorCount',
          value: colorCount.toDouble(),
          min: 2,
          max: 8,
          divisions: 6,
          onChanged: isBusy ? null : (v) => onColorCountChanged(v.round()),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Despeckle (3×3 Majority)'),
          subtitle: Text(
            'Reduces isolated 1-pixel noise before tracing.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          value: despeckle,
          onChanged: isBusy ? null : onDespeckleChanged,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Snap Darkest → #20 Black'),
          subtitle: Text(
            'Pins dark outlines to true black so edges stay crisp.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          value: snapDarkestToBlack,
          onChanged: isBusy ? null : onSnapDarkestToBlackChanged,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Outline Boost (Close Gaps)'),
          subtitle: Text(
            'Bridges 1–2 px gaps in dark linework into continuous contours.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          value: outlineBoost,
          onChanged: isBusy ? null : onOutlineBoostChanged,
        ),
        const Divider(height: 24),
        Text(
          'Quantized Palette → Brother Threads',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 10),
        if (quantized == null || quantized.paletteArgb.isEmpty)
          Text(
            'Import an image first to preview quantized colors.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          )
        else
          ...List.generate(quantized.paletteArgb.length, (i) {
            final argb = quantized.paletteArgb[i];
            final brother = BrotherPalette.findNearestArgb(argb);
            final pct = quantized.pixelCounts.isEmpty
                ? 0.0
                : (quantized.pixelCounts[i] /
                        quantized.pixelCounts.fold<int>(0, (a, b) => a + b)) *
                    100.0;
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  _Swatch(color: Color(argb)),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.arrow_forward_rounded, size: 14),
                  ),
                  _Swatch(color: Color(brother.argb)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '#${brother.index} ${brother.name}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${pct.toStringAsFixed(1)}% area',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: (isBusy || quantized == null) ? null : onProceedToStitches,
          icon: const Icon(Icons.arrow_forward_rounded),
          label: const Text('Continue to Stitches'),
        ),
      ],
    );
  }

  Widget _buildGenerateStitchesSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final currentDesign = design;
    final selectedCard = _buildSelectedObjectCard(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selectedCard != null) ...[
          selectedCard,
          const SizedBox(height: 14),
        ] else if (currentDesign != null && currentDesign.objects.isNotEmpty) ...[
          Text(
            'Tip: Click any shape on the canvas to edit it individually.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
          ),
          const SizedBox(height: 10),
        ],
        Text('Default Stitch Type', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<StitchFillType>(
          showSelectedIcon: false,
          style: const ButtonStyle(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          segments: const [
            ButtonSegment(
              value: StitchFillType.tatamiFill,
              label: Text('Tatami', style: TextStyle(fontSize: 12)),
              tooltip: 'Tatami Fill scanlines',
            ),
            ButtonSegment(
              value: StitchFillType.fillAndOutline,
              label: Text('Both', style: TextStyle(fontSize: 12)),
              tooltip: 'Both (Fill + Outline)',
            ),
            ButtonSegment(
              value: StitchFillType.satin,
              label: Text('Satin', style: TextStyle(fontSize: 12)),
              tooltip: 'Satin zig-zag column along contours',
            ),
            ButtonSegment(
              value: StitchFillType.runningStitch,
              label: Text('Run', style: TextStyle(fontSize: 12)),
              tooltip: 'Running Stitch outline',
            ),
          ],
          selected: {globalFillType},
          onSelectionChanged:
              isBusy ? null : (set) => onGlobalFillTypeChanged(set.first),
        ),
        const SizedBox(height: 4),
        Text(
          switch (globalFillType) {
            StitchFillType.tatamiFill => 'Parallel angled Tatami scanlines.',
            StitchFillType.fillAndOutline =>
              'Tatami fill plus a clean perimeter running-stitch outline.',
            StitchFillType.satin =>
              'Smooth perpendicular zig-zag Satin column along contours.',
            StitchFillType.runningStitch =>
              'Evenly subdivided running-stitch border around each region.',
          },
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Auto-detect Thin Dark Outlines',
            style: TextStyle(fontSize: 13),
          ),
          subtitle: Text(
            'Dark outline layers get continuous Tatami fill + perimeter outline.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
          value: autoDetectThinOutlines,
          onChanged: isBusy ? null : onAutoDetectThinOutlinesChanged,
        ),
        if (globalFillType.usesAngle)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Edge-Run Underlay (0.4 mm inset)',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: Text(
              'Stitches a lightweight inset perimeter before Tatami fill to stabilize fabric.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            value: edgeRunUnderlay,
            onChanged: isBusy ? null : onEdgeRunUnderlayChanged,
          ),
        if (globalFillType.isSatin)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Center-Walk Underlay',
              style: TextStyle(fontSize: 13),
            ),
            subtitle: Text(
              'Runs down the path centerline before Satin zig-zag to prevent puckering.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            value: centerWalkUnderlay,
            onChanged: isBusy ? null : onCenterWalkUnderlayChanged,
          ),
        const SizedBox(height: 8),
        _SliderRow(
          label: 'Target Width',
          valueLabel: '${targetWidthMm.toStringAsFixed(0)} mm',
          value: targetWidthMm,
          min: 30,
          max: 180,
          divisions: 30,
          onChanged: isBusy ? null : onTargetWidthChanged,
        ),
        if (globalFillType.usesAngle) ...[
          const SizedBox(height: 8),
          _SliderRow(
            label: 'Row Density',
            valueLabel: '${densityMm.toStringAsFixed(2)} mm',
            value: densityMm,
            min: 0.25,
            max: 1.00,
            divisions: 15,
            onChanged: isBusy ? null : onDensityChanged,
          ),
        ],
        if (globalFillType.isSatin) ...[
          const SizedBox(height: 8),
          _SliderRow(
            label: 'Satin Width',
            valueLabel: '${satinWidthMm.toStringAsFixed(1)} mm',
            value: satinWidthMm,
            min: 0.8,
            max: 6.0,
            divisions: 26,
            onChanged: isBusy ? null : onSatinWidthChanged,
          ),
          const SizedBox(height: 8),
          _SliderRow(
            label: 'Satin Density',
            valueLabel: '${satinDensityMm.toStringAsFixed(2)} mm',
            value: satinDensityMm,
            min: 0.25,
            max: 1.00,
            divisions: 15,
            onChanged: isBusy ? null : onSatinDensityChanged,
          ),
        ],
        const SizedBox(height: 8),
        _SliderRow(
          label: 'Max Stitch Length',
          valueLabel: '${stitchLengthMm.toStringAsFixed(1)} mm',
          value: stitchLengthMm,
          min: 1.5,
          max: 6.0,
          divisions: 9,
          onChanged: isBusy ? null : onStitchLengthChanged,
        ),
        const SizedBox(height: 8),
        _SliderRow(
          label: 'Polygon Simplify',
          valueLabel: '${simplifyTolerancePx.toStringAsFixed(1)} px',
          value: simplifyTolerancePx,
          min: 0.2,
          max: 3.0,
          divisions: 28,
          onChanged: isBusy ? null : onSimplifyToleranceChanged,
        ),
        const SizedBox(height: 8),
        _SliderRow(
          label: 'Pull Compensation',
          valueLabel: '${pullCompensationMm.toStringAsFixed(2)} mm',
          value: pullCompensationMm,
          min: 0.0,
          max: 0.50,
          divisions: 10,
          onChanged: isBusy ? null : onPullCompensationChanged,
        ),
        const SizedBox(height: 8),
        _SliderRow(
          label: 'Min Region Size',
          valueLabel: '${minRegionPercent.toStringAsFixed(2)}%',
          value: minRegionPercent,
          min: 0.0,
          max: 0.50,
          divisions: 50,
          onChanged: isBusy ? null : onMinRegionPercentChanged,
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: (isBusy || quantizedResult == null)
              ? null
              : onGenerateStitches,
          icon: const Icon(Icons.bolt_rounded),
          label: const Text('Generate Stitches'),
        ),
        if (currentDesign != null && currentDesign.objects.isNotEmpty) ...[
          const Divider(height: 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Layer Controls',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              TextButton.icon(
                onPressed: isBusy ? null : onResetAutoOffsetAngles,
                icon: const Icon(Icons.rotate_right_rounded, size: 15),
                label: const Text('Auto Angles', style: TextStyle(fontSize: 12)),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...currentDesign.objects.map(
            (obj) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: obj.visible ? 'Hide layer' : 'Show layer',
                        icon: Icon(
                          obj.visible
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_outlined,
                          size: 16,
                          color: obj.visible
                              ? cs.onSurfaceVariant
                              : cs.onSurfaceVariant.withValues(alpha: 0.4),
                        ),
                        visualDensity: VisualDensity.compact,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        padding: EdgeInsets.zero,
                        onPressed: () =>
                            onToggleLayerVisibility(obj.id, !obj.visible),
                      ),
                      const SizedBox(width: 2),
                      _Swatch(color: Color(obj.color.argb)),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${obj.color.name} (${obj.stitchCount})',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownButtonHideUnderline(
                        child: DropdownButton<StitchFillType>(
                          value: obj.fillType,
                          isDense: true,
                          style: TextStyle(fontSize: 11, color: cs.onSurface),
                          items: const [
                            DropdownMenuItem(
                              value: StitchFillType.tatamiFill,
                              child: Text('Tatami'),
                            ),
                            DropdownMenuItem(
                              value: StitchFillType.fillAndOutline,
                              child: Text('Fill + Outline'),
                            ),
                            DropdownMenuItem(
                              value: StitchFillType.satin,
                              child: Text('Satin'),
                            ),
                            DropdownMenuItem(
                              value: StitchFillType.runningStitch,
                              child: Text('Running'),
                            ),
                          ],
                          onChanged: isBusy
                              ? null
                              : (val) {
                                  if (val != null) {
                                    onChangeLayerFillType(obj.id, val);
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                  if (obj.autoThinStrokes &&
                      obj.fillType != StitchFillType.runningStitch)
                    Padding(
                      padding: const EdgeInsets.only(left: 30, top: 2),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: cs.primaryContainer.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Thin→Run',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (obj.fillType.isSatin) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          'Width',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                            ),
                            child: Slider(
                              value: obj.satinWidthMm.clamp(0.8, 6.0),
                              min: 0.8,
                              max: 6.0,
                              divisions: 26,
                              onChanged: isBusy
                                  ? null
                                  : (val) =>
                                      onChangeLayerSatinWidth(obj.id, val),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Text(
                            '${obj.satinWidthMm.toStringAsFixed(1)} mm',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        Text(
                          'Dens.',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                            ),
                            child: Slider(
                              value: obj.satinDensityMm.clamp(0.25, 1.00),
                              min: 0.25,
                              max: 1.00,
                              divisions: 15,
                              onChanged: isBusy
                                  ? null
                                  : (val) =>
                                      onChangeLayerSatinDensity(obj.id, val),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 44,
                          child: Text(
                            obj.satinDensityMm.toStringAsFixed(2),
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Center-Walk Underlay',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          SizedBox(
                            height: 24,
                            child: Switch(
                              value: obj.centerWalkUnderlay,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onChanged: isBusy
                                  ? null
                                  : (val) => onChangeLayerCenterWalkUnderlay(
                                        obj.id,
                                        val,
                                      ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (obj.fillType.usesAngle) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Text(
                          'Angle',
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 2.5,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6,
                              ),
                              overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12,
                              ),
                            ),
                            child: Slider(
                              value: obj.stitchAngleDeg.clamp(0.0, 180.0),
                              min: 0.0,
                              max: 180.0,
                              divisions: 36,
                              onChanged: isBusy
                                  ? null
                                  : (val) => onChangeLayerAngle(obj.id, val),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 34,
                          child: Text(
                            '${obj.stitchAngleDeg.toStringAsFixed(0)}°',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: cs.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildPreviewExportSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final d = design;
    if (d == null) {
      return Text(
        'Generate stitches in Step 3 before previewing and exporting.',
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
      );
    }

    final bounds = d.bounds;
    final selectedCard = _buildSelectedObjectCard(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selectedCard != null) ...[
          selectedCard,
          const SizedBox(height: 14),
        ] else ...[
          Text(
            'Tip: Click any shape on the canvas to edit it individually.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
          ),
          const SizedBox(height: 10),
        ],
        TextFormField(
          initialValue: designName,
          decoration: const InputDecoration(
            labelText: 'Design Label (LA:)',
            helperText: 'Up to 16 ASCII characters embedded in PEC header',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          maxLength: 16,
          onChanged: onDesignNameChanged,
        ),
        const SizedBox(height: 12),
        _InfoCard(
          title: 'Design Statistics',
          rows: [
            ('Total Stitches', '${d.totalStitchCount}'),
            ('Jumps / Trims', '${d.totalJumpCount}'),
            ('Active Colors', '${d.activeColorCount} / ${d.objects.length}'),
            (
              'Dimensions',
              '${bounds.width.toStringAsFixed(1)} × ${bounds.height.toStringAsFixed(1)} mm',
            ),
          ],
        ),
        const Divider(height: 24),
        Text(
          'Color Layers (Preview & Export)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        ...d.objects.map(
          (obj) => Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.circular(8),
            ),
            child: CheckboxListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              controlAffinity: ListTileControlAffinity.leading,
              value: obj.visible,
              onChanged: (checked) {
                onToggleLayerVisibility(obj.id, checked ?? false);
              },
              title: Row(
                children: [
                  _Swatch(color: Color(obj.color.argb)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '#${obj.color.brotherIndex} ${obj.color.name}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(left: 26),
                child: Text(
                  '${obj.stitchCount} stitches • '
                  '${obj.fillType.displayLabel}'
                  '${obj.fillType.usesAngle ? ' • ${obj.stitchAngleDeg.toStringAsFixed(0)}°' : ''}'
                  '${obj.fillType.isSatin ? ' • ${obj.satinWidthMm.toStringAsFixed(1)} mm' : ''}',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: (isBusy || d.activeColorCount == 0) ? null : onExportPes,
          icon: const Icon(Icons.download_rounded),
          label: const Text('Export .PES (#PES0001)'),
        ),
      ],
    );
  }

  Widget? _buildSelectedObjectCard(BuildContext context) {
    final targetId = selectedRegionId;
    final d = design;
    if (targetId == null || d == null) return null;

    StitchObject? layer;
    StitchRegion? region;
    var objectIndex = 0;

    for (final obj in d.objects) {
      final regs = obj.effectiveRegions;
      for (var i = 0; i < regs.length; i++) {
        if (regs[i].id == targetId) {
          layer = obj;
          region = regs[i];
          objectIndex = i;
          break;
        }
      }
      if (region != null) break;
    }

    if (layer == null || region == null) return null;

    final cs = Theme.of(context).colorScheme;
    final activeLayer = layer;
    final activeRegion = region;
    final ov = activeRegion.override;
    final effFill = ov.fillType ?? activeLayer.fillType;
    final effAngle = ov.angleDeg ?? activeLayer.stitchAngleDeg;
    final effRowDensity = ov.rowDensityMm ?? activeLayer.densityMm;
    final effSatinWidth = ov.satinWidthMm ?? activeLayer.satinWidthMm;
    final effSatinDensity = ov.satinDensityMm ?? activeLayer.satinDensityMm;
    final effVisible = ov.visible ?? true;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0x1806B6D4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFF06B6D4).withValues(alpha: 0.7),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Swatch(color: Color(activeLayer.color.argb)),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Selected Object',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.8,
                        color: const Color(0xFF22D3EE),
                      ),
                    ),
                    Text(
                      '${activeLayer.color.name} #${objectIndex + 1}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Clear Selection',
                icon: const Icon(Icons.close_rounded, size: 18),
                visualDensity: VisualDensity.compact,
                onPressed: onClearSelection,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Object Visible',
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
              SizedBox(
                height: 24,
                child: Switch(
                  value: effVisible,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: isBusy
                      ? null
                      : (v) => onUpdateRegionOverride(
                            activeLayer.id,
                            activeRegion.id,
                            ov.copyWith(visible: v),
                          ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<StitchFillType>(
            showSelectedIcon: false,
            style: const ButtonStyle(
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            segments: const [
              ButtonSegment(
                value: StitchFillType.tatamiFill,
                label: Text('Tatami', style: TextStyle(fontSize: 11)),
              ),
              ButtonSegment(
                value: StitchFillType.fillAndOutline,
                label: Text('Both', style: TextStyle(fontSize: 11)),
              ),
              ButtonSegment(
                value: StitchFillType.satin,
                label: Text('Satin', style: TextStyle(fontSize: 11)),
              ),
              ButtonSegment(
                value: StitchFillType.runningStitch,
                label: Text('Run', style: TextStyle(fontSize: 11)),
              ),
            ],
            selected: {effFill},
            onSelectionChanged: isBusy
                ? null
                : (set) => onUpdateRegionOverride(
                      activeLayer.id,
                      activeRegion.id,
                      ov.copyWith(fillType: set.first),
                    ),
          ),
          if (effFill.usesAngle) ...[
            const SizedBox(height: 6),
            _CompactSliderRow(
              label: 'Angle',
              valueLabel: '${effAngle.toStringAsFixed(0)}°',
              value: effAngle.clamp(0.0, 180.0),
              min: 0.0,
              max: 180.0,
              divisions: 36,
              onChanged: isBusy
                  ? null
                  : (v) => onUpdateRegionOverride(
                        activeLayer.id,
                        activeRegion.id,
                        ov.copyWith(angleDeg: v),
                      ),
            ),
            _CompactSliderRow(
              label: 'Dens.',
              valueLabel: '${effRowDensity.toStringAsFixed(2)} mm',
              value: effRowDensity.clamp(0.25, 1.00),
              min: 0.25,
              max: 1.00,
              divisions: 15,
              onChanged: isBusy
                  ? null
                  : (v) => onUpdateRegionOverride(
                        activeLayer.id,
                        activeRegion.id,
                        ov.copyWith(rowDensityMm: v),
                      ),
            ),
          ],
          if (effFill.isSatin) ...[
            const SizedBox(height: 6),
            _CompactSliderRow(
              label: 'Width',
              valueLabel: '${effSatinWidth.toStringAsFixed(1)} mm',
              value: effSatinWidth.clamp(0.8, 6.0),
              min: 0.8,
              max: 6.0,
              divisions: 26,
              onChanged: isBusy
                  ? null
                  : (v) => onUpdateRegionOverride(
                        activeLayer.id,
                        activeRegion.id,
                        ov.copyWith(satinWidthMm: v),
                      ),
            ),
            _CompactSliderRow(
              label: 'Dens.',
              valueLabel: '${effSatinDensity.toStringAsFixed(2)} mm',
              value: effSatinDensity.clamp(0.25, 1.00),
              min: 0.25,
              max: 1.00,
              divisions: 15,
              onChanged: isBusy
                  ? null
                  : (v) => onUpdateRegionOverride(
                        activeLayer.id,
                        activeRegion.id,
                        ov.copyWith(satinDensityMm: v),
                      ),
            ),
          ],
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: (isBusy || !ov.hasAnyOverride)
                  ? null
                  : () =>
                      onResetRegionOverride(activeLayer.id, activeRegion.id),
              icon: const Icon(Icons.restore_rounded, size: 15),
              label: const Text(
                'Reset to Layer Default',
                style: TextStyle(fontSize: 12),
              ),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSliderRow extends StatelessWidget {
  const _CompactSliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(
            label,
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 50,
          child: Text(
            valueLabel,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: cs.primary,
            ),
          ),
        ),
      ],
    );
  }
}

class _StepTitle extends StatelessWidget {
  const _StepTitle({required this.step});

  final WorkflowStep step;

  @override
  Widget build(BuildContext context) {
    final (index, title, icon) = switch (step) {
      WorkflowStep.importImage => ('Step 1', 'Import Image', Icons.image_rounded),
      WorkflowStep.cleanColors => (
          'Step 2',
          'Clean Colors',
          Icons.palette_rounded
        ),
      WorkflowStep.generateStitches => (
          'Step 3',
          'Generate Stitches',
          Icons.auto_fix_high_rounded
        ),
      WorkflowStep.previewExport => (
          'Step 4',
          'Preview & Export',
          Icons.file_download_rounded
        ),
    };

    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: cs.primaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 18, color: cs.onPrimaryContainer),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              index.toUpperCase(),
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: cs.primary,
              ),
            ),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodyMedium),
            Text(
              valueLabel,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.title,
    required this.rows,
  });

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          ...rows.map(
            (r) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    r.$1,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  Flexible(
                    child: Text(
                      r.$2,
                      textAlign: TextAlign.right,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
