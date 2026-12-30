import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../exporters/brother_palette.dart';
import '../exporters/pes_exporter.dart';
import '../models/design.dart';
import '../models/stitch_object.dart';
import '../pipeline/color_quantizer.dart';
import '../pipeline/stitch_generator.dart';
import '../pipeline/vectorizer.dart';
import 'properties_panel.dart';
import 'stitch_canvas.dart';

/// Main studio screen orchestrating the 4-step offline embroidery workflow.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ColorQuantizer _quantizer = const ColorQuantizer();
  final Vectorizer _vectorizer = const Vectorizer();
  final StitchGenerator _stitchGenerator = const StitchGenerator();
  final PesExporter _pesExporter = const PesExporter();

  WorkflowStep _step = WorkflowStep.importImage;
  bool _isBusy = false;

  // Step 1: Imported image bytes.
  Uint8List? _sourceImageBytes;
  String? _sourceFileName;
  int? _originalWidth;
  int? _originalHeight;

  // Step 2: Color quantization.
  int _colorCount = 4;
  bool _despeckle = true;
  bool _snapDarkestToBlack = true;
  bool _outlineBoost = true;
  QuantizedImageResult? _quantizedResult;

  // Step 3: Vectorization & stitch generation parameters.
  double _targetWidthMm = 90.0;
  StitchFillType _globalFillType = StitchFillType.tatamiFill;
  double _densityMm = 0.40;
  double _stitchLengthMm = 3.0;
  double _satinWidthMm = 1.2;
  double _satinDensityMm = 0.35;
  double _simplifyTolerancePx = 1.4;
  double _pullCompensationMm = 0.25;
  double _minRegionPercent = 0.05;
  bool _autoDetectThinOutlines = true;
  bool _edgeRunUnderlay = true;
  bool _centerWalkUnderlay = true;

  // Step 4: Design & export.
  String _designName = 'OPEN_STITCH';
  EmbroideryDesign? _design;
  String? _selectedRegionId;

  void _showMessage(String text, {bool isError = false}) {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: isError ? cs.errorContainer : cs.surfaceContainerHigh,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _pickImage() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg'],
        dialogTitle: 'Select PNG or JPG image',
      );
      if (files.isEmpty) return;
      final file = files.first;
      final bytes = await file.readAsBytes();
      final baseName = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      await _loadImageBytes(
        bytes,
        fileName: file.name,
        suggestedName: baseName,
      );
    } catch (e) {
      _showMessage('Failed to load image: $e', isError: true);
    }
  }

  Future<void> _loadBuiltInSample() async {
    setState(() => _isBusy = true);
    await Future<void>.delayed(Duration.zero);
    try {
      final sampleBytes = _createSampleEmblemPng();
      await _loadImageBytes(
        sampleBytes,
        fileName: 'sample_emblem.png',
        suggestedName: 'STITCH_EMBLEM',
      );
    } catch (e) {
      if (mounted) setState(() => _isBusy = false);
      _showMessage('Failed to generate sample emblem: $e', isError: true);
    }
  }

  Future<void> _loadImageBytes(
    Uint8List bytes, {
    required String fileName,
    required String suggestedName,
  }) async {
    setState(() => _isBusy = true);
    await Future<void>.delayed(Duration.zero);

    try {
      final sanitized = suggestedName
          .toUpperCase()
          .replaceAll(RegExp(r'[^A-Z0-9_\- ]'), '_');
      final trimmedName = sanitized.isEmpty
          ? 'OPEN_STITCH'
          : sanitized.substring(0, math.min(16, sanitized.length));

      final quantized = _quantizer.quantizeBytes(
        bytes,
        colorCount: _colorCount,
        despeckle: _despeckle,
        snapDarkestToBlack: _snapDarkestToBlack,
        outlineBoost: _outlineBoost,
      );

      if (!mounted) return;
      setState(() {
        _sourceImageBytes = bytes;
        _sourceFileName = fileName;
        _originalWidth = quantized.originalWidth;
        _originalHeight = quantized.originalHeight;
        _quantizedResult = quantized;
        _designName = trimmedName;
        _design = null;
        _selectedRegionId = null;
        _step = WorkflowStep.cleanColors;
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      _showMessage('Image processing error: $e', isError: true);
    }
  }

  Future<void> _requantize() async {
    final bytes = _sourceImageBytes;
    if (bytes == null) return;
    setState(() => _isBusy = true);
    await Future<void>.delayed(Duration.zero);

    try {
      final quantized = _quantizer.quantizeBytes(
        bytes,
        colorCount: _colorCount,
        despeckle: _despeckle,
        snapDarkestToBlack: _snapDarkestToBlack,
        outlineBoost: _outlineBoost,
      );
      if (!mounted) return;
      setState(() {
        _quantizedResult = quantized;
        _design = null;
        _selectedRegionId = null;
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      _showMessage('Quantization error: $e', isError: true);
    }
  }

  Future<void> _generateStitches({bool advanceToPreview = true}) async {
    final quantized = _quantizedResult;
    if (quantized == null) return;

    setState(() => _isBusy = true);
    await Future<void>.delayed(Duration.zero);

    try {
      final layers = _vectorizer.vectorize(
        quantized,
        targetWidthMm: _targetWidthMm,
        simplifyTolerancePx: _simplifyTolerancePx,
        minAreaFraction: _minRegionPercent / 100.0,
        preserveAllColors: true,
      );

      // Render fills first, dark outline layers on top of fills, and #29 White
      // highlights on very top of #20 Black so eye sparkles never get buried.
      int layerZOrder(VectorizedLayer layer) {
        final brother = BrotherPalette.findNearestArgb(layer.colorArgb);
        if (brother.index == 29) return 2; // #29 White highlights on very top
        if (StitchGenerator.isDarkColor(layer.colorArgb) ||
            brother.index == 20) {
          return 1; // Dark outlines above fills
        }
        return 0; // Base fills
      }

      final sortedLayers = List<VectorizedLayer>.from(layers)
        ..sort((a, b) => layerZOrder(a).compareTo(layerZOrder(b)));

      final objects = <StitchObject>[];
      for (var i = 0; i < sortedLayers.length; i++) {
        final layer = sortedLayers[i];
        final brother = BrotherPalette.findNearestArgb(layer.colorArgb);
        final layerAngle = StitchGenerator.defaultAngleForLayer(i);
        final isDark = StitchGenerator.isDarkColor(layer.colorArgb);
        final autoThin = _autoDetectThinOutlines && isDark;
        // Closed dark outline regions get continuous Tatami Fill + perimeter
        // Running Stitch so wide parts (like ear tips) fill solidly while thin
        // lines stay crisp and never drop out.
        final layerFillType =
            autoThin ? StitchFillType.fillAndOutline : _globalFillType;
        final regions = [
          for (var r = 0; r < layer.polygons.length; r++)
            StitchRegion(
              id: 'layer_${i}_obj_$r',
              polygon: layer.polygons[r],
            ),
        ];
        final stitches = _stitchGenerator.generateForRegions(
          regions: regions,
          defaultFillType: layerFillType,
          defaultAngleDeg: layerAngle,
          defaultDensityMm: _densityMm,
          stitchLengthMm: _stitchLengthMm,
          autoThinStrokesAsRunning: autoThin,
          pullCompensationMm: _pullCompensationMm,
          edgeRunUnderlay: _edgeRunUnderlay,
          defaultSatinWidthMm: _satinWidthMm,
          defaultSatinDensityMm: _satinDensityMm,
          centerWalkUnderlay: _centerWalkUnderlay,
        );
        objects.add(
          StitchObject(
            id: 'layer_$i',
            name: brother.name,
            color: brother.toThreadColor(),
            sourceColorArgb: layer.colorArgb,
            fillType: layerFillType,
            stitchAngleDeg: layerAngle,
            densityMm: _densityMm,
            stitchLengthMm: _stitchLengthMm,
            polygons: layer.polygons,
            regions: regions,
            stitches: stitches,
            autoThinStrokes: autoThin,
            satinWidthMm: _satinWidthMm,
            satinDensityMm: _satinDensityMm,
            centerWalkUnderlay: _centerWalkUnderlay,
          ),
        );
      }

      final aspect = quantized.height / math.max(1, quantized.width);
      final design = EmbroideryDesign(
        name: _designName,
        targetWidthMm: _targetWidthMm,
        targetHeightMm: _targetWidthMm * aspect,
        objects: objects,
      );

      if (!mounted) return;
      setState(() {
        _design = design;
        _selectedRegionId = null;
        if (advanceToPreview) {
          _step = WorkflowStep.previewExport;
        }
        _isBusy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      _showMessage('Stitch generation error: $e', isError: true);
    }
  }

  StitchObject _regenerateLayer(StitchObject obj) {
    return obj.copyWith(
      stitches: _stitchGenerator.generateForRegions(
        regions: obj.effectiveRegions,
        defaultFillType: obj.fillType,
        defaultAngleDeg: obj.stitchAngleDeg,
        defaultDensityMm: obj.densityMm,
        stitchLengthMm: obj.stitchLengthMm,
        autoThinStrokesAsRunning: obj.autoThinStrokes,
        pullCompensationMm: _pullCompensationMm,
        edgeRunUnderlay: _edgeRunUnderlay,
        defaultSatinWidthMm: obj.satinWidthMm,
        defaultSatinDensityMm: obj.satinDensityMm,
        centerWalkUnderlay: obj.centerWalkUnderlay,
      ),
    );
  }

  void _selectRegion(String? regionId) {
    setState(() => _selectedRegionId = regionId);
  }

  void _updateRegionOverride(
    String layerId,
    String regionId,
    StitchRegionOverride override,
  ) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            if (obj.id == layerId)
              _regenerateLayer(obj.withRegionOverride(regionId, override))
            else
              obj,
        ],
      );
    });
  }

  void _resetRegionOverride(String layerId, String regionId) {
    _updateRegionOverride(layerId, regionId, const StitchRegionOverride());
  }

  void _toggleLayerVisibility(String layerId, bool visible) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            obj.id == layerId ? obj.copyWith(visible: visible) : obj,
        ],
      );
    });
  }

  void _changeLayerFillType(String layerId, StitchFillType fillType) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            if (obj.id == layerId)
              _regenerateLayer(obj.copyWith(fillType: fillType))
            else
              obj,
        ],
      );
    });
  }

  void _changeLayerAngle(String layerId, double angleDeg) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            if (obj.id == layerId)
              _regenerateLayer(obj.copyWith(stitchAngleDeg: angleDeg))
            else
              obj,
        ],
      );
    });
  }

  void _changeLayerSatinWidth(String layerId, double widthMm) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            if (obj.id == layerId)
              _regenerateLayer(obj.copyWith(satinWidthMm: widthMm))
            else
              obj,
        ],
      );
    });
  }

  void _changeLayerSatinDensity(String layerId, double densityMm) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            if (obj.id == layerId)
              _regenerateLayer(obj.copyWith(satinDensityMm: densityMm))
            else
              obj,
        ],
      );
    });
  }

  void _changeLayerCenterWalkUnderlay(String layerId, bool enabled) {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (final obj in current.objects)
            if (obj.id == layerId)
              _regenerateLayer(obj.copyWith(centerWalkUnderlay: enabled))
            else
              obj,
        ],
      );
    });
  }

  void _resetAutoOffsetAngles() {
    final current = _design;
    if (current == null) return;
    setState(() {
      _design = current.copyWith(
        objects: [
          for (var i = 0; i < current.objects.length; i++)
            _regenerateLayer(
              current.objects[i].copyWith(
                stitchAngleDeg: StitchGenerator.defaultAngleForLayer(i),
              ),
            ),
        ],
      );
    });
  }

  Future<void> _exportPes() async {
    final current = _design;
    if (current == null || current.activeColorCount == 0) return;

    setState(() => _isBusy = true);
    try {
      final namedDesign = current.copyWith(name: _designName);
      final bytes = _pesExporter.export(namedDesign);
      final fileBase = _designName
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9_\-]'), '_');
      final fileName = '${fileBase.isEmpty ? 'open_stitch' : fileBase}.pes';

      final savedUri = await FilePicker.saveFile(
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/octet-stream',
        dialogTitle: 'Export Brother .PES Embroidery File',
        darwinOptions: const DarwinOptions(saveExtensions: ['pes']),
        windowsOptions: const WindowsOptions(saveExtensions: ['pes']),
        linuxOptions: const LinuxOptions(saveExtensions: ['pes']),
      );

      if (savedUri != null) {
        _showMessage('Exported $fileName (${bytes.length} bytes)');
      }
    } catch (e) {
      _showMessage('Export failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Generates a crisp 4-color emblem PNG in pure Dart for instant offline testing.
  Uint8List _createSampleEmblemPng() {
    const size = 140;
    final canvas = img.Image(width: size, height: size, numChannels: 4);

    const cx = size * 0.5;
    const cy = size * 0.5;

    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final dx = x - cx;
        final dy = y - cy;
        final dist = math.sqrt(dx * dx + dy * dy);
        final manhattan = dx.abs() + dy.abs();

        if (dist <= 60) {
          // Outer navy circle.
          var r = 14, g = 31, b = 124;
          if (dist <= 47) {
            // Teal inner disc.
            r = 0;
            g = 135;
            b = 119;
          }
          if (manhattan <= 32) {
            // Gold diamond center.
            r = 255;
            g = 217;
            b = 17;
          }
          if (dist <= 10) {
            // Red jewel center.
            r = 237;
            g = 23;
            b = 31;
          }
          canvas.setPixelRgba(x, y, r, g, b, 255);
        } else {
          canvas.setPixelRgba(x, y, 0, 0, 0, 0);
        }
      }
    }

    return Uint8List.fromList(img.encodePng(canvas));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Icon(Icons.gesture_rounded, color: cs.primary),
            const SizedBox(width: 10),
            const Text(
              'Open Stitch Studio',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'v0.1',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(54),
          child: _WorkflowStepBar(
            currentStep: _step,
            canVisitClean: _sourceImageBytes != null,
            canVisitGenerate: _quantizedResult != null,
            canVisitPreview: _design != null && _design!.objects.isNotEmpty,
            onStepSelected: (s) {
              setState(() => _step = s);
              if (s == WorkflowStep.generateStitches &&
                  _design == null &&
                  _quantizedResult != null) {
                _generateStitches(advanceToPreview: false);
              }
            },
          ),
        ),
      ),
      body: Stack(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 880;
                final viewport = _buildMainViewport(context);
                final panel = PropertiesPanel(
                  step: _step,
                  isBusy: _isBusy,
                  sourceFileName: _sourceFileName,
                  imageWidth: _originalWidth,
                  imageHeight: _originalHeight,
                  colorCount: _colorCount,
                  despeckle: _despeckle,
                  snapDarkestToBlack: _snapDarkestToBlack,
                  outlineBoost: _outlineBoost,
                  quantizedResult: _quantizedResult,
                  targetWidthMm: _targetWidthMm,
                  globalFillType: _globalFillType,
                  autoDetectThinOutlines: _autoDetectThinOutlines,
                  edgeRunUnderlay: _edgeRunUnderlay,
                  centerWalkUnderlay: _centerWalkUnderlay,
                  densityMm: _densityMm,
                  stitchLengthMm: _stitchLengthMm,
                  satinWidthMm: _satinWidthMm,
                  satinDensityMm: _satinDensityMm,
                  simplifyTolerancePx: _simplifyTolerancePx,
                  pullCompensationMm: _pullCompensationMm,
                  minRegionPercent: _minRegionPercent,
                  designName: _designName,
                  design: _design,
                  selectedRegionId: _selectedRegionId,
                  onPickImage: _pickImage,
                  onLoadSample: _loadBuiltInSample,
                  onColorCountChanged: (val) {
                    setState(() => _colorCount = val);
                    _requantize();
                  },
                  onDespeckleChanged: (val) {
                    setState(() => _despeckle = val);
                    _requantize();
                  },
                  onSnapDarkestToBlackChanged: (val) {
                    setState(() => _snapDarkestToBlack = val);
                    _requantize();
                  },
                  onOutlineBoostChanged: (val) {
                    setState(() => _outlineBoost = val);
                    _requantize();
                  },
                  onProceedToStitches: () {
                    setState(() => _step = WorkflowStep.generateStitches);
                    if (_design == null && _quantizedResult != null) {
                      _generateStitches(advanceToPreview: false);
                    }
                  },
                  onTargetWidthChanged: (v) =>
                      setState(() => _targetWidthMm = v),
                  onGlobalFillTypeChanged: (v) =>
                      setState(() => _globalFillType = v),
                  onAutoDetectThinOutlinesChanged: (v) =>
                      setState(() => _autoDetectThinOutlines = v),
                  onEdgeRunUnderlayChanged: (v) =>
                      setState(() => _edgeRunUnderlay = v),
                  onCenterWalkUnderlayChanged: (v) =>
                      setState(() => _centerWalkUnderlay = v),
                  onDensityChanged: (v) => setState(() => _densityMm = v),
                  onStitchLengthChanged: (v) =>
                      setState(() => _stitchLengthMm = v),
                  onSatinWidthChanged: (v) =>
                      setState(() => _satinWidthMm = v),
                  onSatinDensityChanged: (v) =>
                      setState(() => _satinDensityMm = v),
                  onSimplifyToleranceChanged: (v) =>
                      setState(() => _simplifyTolerancePx = v),
                  onPullCompensationChanged: (v) =>
                      setState(() => _pullCompensationMm = v),
                  onMinRegionPercentChanged: (v) =>
                      setState(() => _minRegionPercent = v),
                  onGenerateStitches: () =>
                      _generateStitches(advanceToPreview: true),
                  onDesignNameChanged: (v) => setState(() => _designName = v),
                  onToggleLayerVisibility: _toggleLayerVisibility,
                  onChangeLayerFillType: _changeLayerFillType,
                  onChangeLayerAngle: _changeLayerAngle,
                  onChangeLayerSatinWidth: _changeLayerSatinWidth,
                  onChangeLayerSatinDensity: _changeLayerSatinDensity,
                  onChangeLayerCenterWalkUnderlay:
                      _changeLayerCenterWalkUnderlay,
                  onResetAutoOffsetAngles: _resetAutoOffsetAngles,
                  onClearSelection: () => _selectRegion(null),
                  onUpdateRegionOverride: _updateRegionOverride,
                  onResetRegionOverride: _resetRegionOverride,
                  onExportPes: _exportPes,
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: viewport),
                      const SizedBox(width: 14),
                      SizedBox(width: 340, child: panel),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 3, child: viewport),
                    const SizedBox(height: 12),
                    Expanded(flex: 2, child: panel),
                  ],
                );
              },
            ),
          ),
          if (_isBusy)
            Positioned.fill(
              child: ColoredBox(
                color: Colors.black45,
                child: const Center(
                  child: Card(
                    child: Padding(
                      padding: EdgeInsets.all(20),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          ),
                          SizedBox(width: 14),
                          Text('Processing...'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMainViewport(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (_step == WorkflowStep.importImage || _step == WorkflowStep.cleanColors) {
      final original = _sourceImageBytes;
      final quantized = _quantizedResult;

      if (original == null) {
        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0E1318),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: cs.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.add_photo_alternate_outlined,
                  size: 64,
                  color: cs.primary.withValues(alpha: 0.7),
                ),
                const SizedBox(height: 16),
                Text(
                  'Import an image to start digitizing',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  '100% pure-Dart offline processing — PNG/JPG to Brother .PES',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _isBusy ? null : _pickImage,
                      icon: const Icon(Icons.upload_file_rounded),
                      label: const Text('Pick PNG / JPG'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isBusy ? null : _loadBuiltInSample,
                      icon: const Icon(Icons.auto_awesome_rounded),
                      label: const Text('Try Sample Emblem'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }

      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF0E1318),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: _ImagePreviewTile(
                title: 'Original Image',
                bytes: original,
              ),
            ),
            if (_step == WorkflowStep.cleanColors && quantized != null) ...[
              const SizedBox(width: 16),
              Expanded(
                child: _ImagePreviewTile(
                  title: 'Quantized ($_colorCount colors)',
                  bytes: quantized.previewPngBytes,
                  pixelated: true,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return StitchCanvas(
      design: _design,
      selectedRegionId: _selectedRegionId,
      onRegionSelected: _selectRegion,
    );
  }
}

class _ImagePreviewTile extends StatelessWidget {
  const _ImagePreviewTile({
    required this.title,
    required this.bytes,
    this.pixelated = false,
  });

  final String title;
  final Uint8List bytes;
  final bool pixelated;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF161D24),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.25),
              ),
            ),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              filterQuality:
                  pixelated ? FilterQuality.none : FilterQuality.medium,
            ),
          ),
        ),
      ],
    );
  }
}

class _WorkflowStepBar extends StatelessWidget {
  const _WorkflowStepBar({
    required this.currentStep,
    required this.canVisitClean,
    required this.canVisitGenerate,
    required this.canVisitPreview,
    required this.onStepSelected,
  });

  final WorkflowStep currentStep;
  final bool canVisitClean;
  final bool canVisitGenerate;
  final bool canVisitPreview;
  final ValueChanged<WorkflowStep> onStepSelected;

  @override
  Widget build(BuildContext context) {
    final steps = [
      (WorkflowStep.importImage, '1. Import', Icons.image_rounded, true),
      (
        WorkflowStep.cleanColors,
        '2. Clean Colors',
        Icons.palette_rounded,
        canVisitClean,
      ),
      (
        WorkflowStep.generateStitches,
        '3. Generate Stitches',
        Icons.auto_fix_high_rounded,
        canVisitGenerate,
      ),
      (
        WorkflowStep.previewExport,
        '4. Preview & Export',
        Icons.file_download_rounded,
        canVisitPreview,
      ),
    ];

    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: steps.length,
        separatorBuilder: (context, index) => Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: cs.onSurfaceVariant.withValues(alpha: 0.5),
        ),
        itemBuilder: (context, index) {
          final (step, label, icon, enabled) = steps[index];
          final active = step == currentStep;
          return Center(
            child: ActionChip(
              avatar: Icon(
                icon,
                size: 16,
                color: active
                    ? cs.onPrimaryContainer
                    : enabled
                        ? cs.onSurfaceVariant
                        : cs.onSurfaceVariant.withValues(alpha: 0.35),
              ),
              label: Text(
                label,
                style: TextStyle(
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active
                      ? cs.onPrimaryContainer
                      : enabled
                          ? cs.onSurface
                          : cs.onSurfaceVariant.withValues(alpha: 0.4),
                ),
              ),
              backgroundColor: active ? cs.primaryContainer : null,
              side: BorderSide(
                color: active
                    ? cs.primary
                    : cs.outlineVariant.withValues(alpha: 0.3),
              ),
              onPressed: enabled ? () => onStepSelected(step) : null,
            ),
          );
        },
      ),
    );
  }
}
