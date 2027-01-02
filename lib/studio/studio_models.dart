import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import '../exporters/brother_palette.dart';
import '../exporters/thread_charts.dart';
import '../models/machine_preset.dart';
import '../src/rust/model/element.dart';
import '../src/rust/model/geometry.dart';
import '../src/rust/model/stitch_plan.dart';
import '../src/rust/trace/vtracer_engine.dart';
import 'bezier_path.dart';
import 'fabric_presets.dart';
import 'swatch_library.dart';
import 'text_lettering.dart';

/// Supported machine-stitch binary and vector export formats.
enum EmbroideryExportFormat {
  pes,
  dst,
  jef,
  exp,
  vp3,
  xxx,
  hus,
  svg;

  String get extension => switch (this) {
        EmbroideryExportFormat.pes => '.pes',
        EmbroideryExportFormat.dst => '.dst',
        EmbroideryExportFormat.jef => '.jef',
        EmbroideryExportFormat.exp => '.exp',
        EmbroideryExportFormat.vp3 => '.vp3',
        EmbroideryExportFormat.xxx => '.xxx',
        EmbroideryExportFormat.hus => '.hus',
        EmbroideryExportFormat.svg => '.svg',
      };

  String get fileLabel => switch (this) {
        EmbroideryExportFormat.pes => '.PES (Brother)',
        EmbroideryExportFormat.dst => '.DST (Tajima)',
        EmbroideryExportFormat.jef => '.JEF (Janome)',
        EmbroideryExportFormat.exp => '.EXP (Melco / Bernina)',
        EmbroideryExportFormat.vp3 => '.VP3 (Pfaff / Husqvarna)',
        EmbroideryExportFormat.xxx => '.XXX (Singer)',
        EmbroideryExportFormat.hus => '.HUS (Husqvarna)',
        EmbroideryExportFormat.svg => '.SVG (Vector)',
      };
}

/// Thrown when an `.ostitch` project file declares a schema version newer
/// than this build supports (or invalid/missing).
class UnsupportedProjectVersionException extends FormatException {
  const UnsupportedProjectVersionException({
    required this.foundVersion,
    required this.maxSupportedVersion,
    required String message,
  }) : super(message);

  final int? foundVersion;
  final int maxSupportedVersion;
}

/// Current `.ostitch` JSON project schema version.
const int ostitchSchemaVersion = 4;

/// Canonical format identifier stored inside `.ostitch` JSON project files.
const String ostitchFormatId = 'open-stitch-studio';

/// Per-object thread swatch override stored inside a named [StudioColorway].
class ColorwaySwatchOverride {
  const ColorwaySwatchOverride({
    required this.brand,
    required this.code,
    required this.name,
    required this.r,
    required this.g,
    required this.b,
    required this.brotherIndex,
  });

  final ThreadBrand brand;
  final String code;
  final String name;
  final int r;
  final int g;
  final int b;
  final int brotherIndex;

  ThreadSwatch toSwatch() => ThreadSwatch(
        brand: brand,
        code: code,
        name: name,
        r: r,
        g: g,
        b: b,
      );

  factory ColorwaySwatchOverride.fromSwatch(ThreadSwatch s) =>
      ColorwaySwatchOverride(
        brand: s.brand,
        code: s.code,
        name: s.name,
        r: s.r,
        g: s.g,
        b: s.b,
        brotherIndex: s.brotherFallbackIndex,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'brand': brand.id,
        'code': code,
        'name': name,
        'r': r,
        'g': g,
        'b': b,
        'brotherIndex': brotherIndex,
      };

  factory ColorwaySwatchOverride.fromJson(Map<String, dynamic> json) {
    final r = _readInt(json['r'], 0).clamp(0, 255);
    final g = _readInt(json['g'], 0).clamp(0, 255);
    final b = _readInt(json['b'], 0).clamp(0, 255);
    final bi = _readInt(json['brotherIndex'], BrotherPalette.findNearest(r, g, b).index)
        .clamp(1, 64);
    return ColorwaySwatchOverride(
      brand: ThreadBrand.fromId(json['brand'] as String?),
      code: json['code'] is String ? json['code'] as String : '$bi',
      name: json['name'] is String ? json['name'] as String : BrotherPalette.byIndex(bi).name,
      r: r,
      g: g,
      b: b,
      brotherIndex: bi,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ColorwaySwatchOverride &&
          other.brand == brand &&
          other.code == code &&
          other.name == name &&
          other.r == r &&
          other.g == g &&
          other.b == b &&
          other.brotherIndex == brotherIndex);

  @override
  int get hashCode => Object.hash(brand, code, name, r, g, b, brotherIndex);
}

/// Non-destructive named thread palette preset stored inside a project file.
class StudioColorway {
  const StudioColorway({
    required this.id,
    required this.name,
    required this.swatchesByObjectId,
    this.isDarkGarment = false,
  });

  final String id;
  final String name;
  final Map<String, ColorwaySwatchOverride> swatchesByObjectId;
  final bool isDarkGarment;

  StudioColorway copyWith({
    String? id,
    String? name,
    Map<String, ColorwaySwatchOverride>? swatchesByObjectId,
    bool? isDarkGarment,
  }) =>
      StudioColorway(
        id: id ?? this.id,
        name: name ?? this.name,
        swatchesByObjectId: swatchesByObjectId ?? this.swatchesByObjectId,
        isDarkGarment: isDarkGarment ?? this.isDarkGarment,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'isDarkGarment': isDarkGarment,
        'swatches': swatchesByObjectId.map(
          (k, v) => MapEntry(k, v.toJson()),
        ),
      };

  factory StudioColorway.fromJson(Map<String, dynamic> json) {
    final rawSwatches = json['swatches'];
    final map = <String, ColorwaySwatchOverride>{};
    if (rawSwatches is Map) {
      rawSwatches.forEach((key, value) {
        if (key is String && value is Map<String, dynamic>) {
          map[key] = ColorwaySwatchOverride.fromJson(value);
        }
      });
    }
    return StudioColorway(
      id: json['id'] is String ? json['id'] as String : 'cw_default',
      name: json['name'] is String ? json['name'] as String : 'Original',
      swatchesByObjectId: map,
      isDarkGarment: _readBool(json['isDarkGarment'], false),
    );
  }
}

/// Stroke endpoint cap style for vector rendering and SVG export.
enum VectorStrokeCap {
  butt,
  round,
  square;

  String get svgName => name;
}

/// Stroke corner join style for vector rendering and SVG export.
enum VectorStrokeJoin {
  miter,
  round,
  bevel;

  String get svgName => name;
}

/// Stroke alignment relative to closed path boundaries.
enum VectorStrokeAlign {
  center,
  inside,
  outside;
}

/// Preset dash patterns (lengths in millimeters).
enum StrokeDashPreset {
  solid,
  dashed,
  dotted,
  dashDot,
  custom;

  List<double> get patternMm => switch (this) {
        StrokeDashPreset.solid => const <double>[],
        StrokeDashPreset.dashed => const <double>[3.0, 2.0],
        StrokeDashPreset.dotted => const <double>[0.5, 1.5],
        StrokeDashPreset.dashDot => const <double>[4.0, 1.5, 0.5, 1.5],
        StrokeDashPreset.custom => const <double>[2.0, 1.0],
      };

  static StrokeDashPreset fromPattern(List<double> pattern) {
    if (pattern.isEmpty) return StrokeDashPreset.solid;
    bool matches(List<double> other) {
      if (pattern.length != other.length) return false;
      for (var i = 0; i < pattern.length; i++) {
        if ((pattern[i] - other[i]).abs() > 0.05) return false;
      }
      return true;
    }

    if (matches(StrokeDashPreset.dashed.patternMm)) {
      return StrokeDashPreset.dashed;
    }
    if (matches(StrokeDashPreset.dotted.patternMm)) {
      return StrokeDashPreset.dotted;
    }
    if (matches(StrokeDashPreset.dashDot.patternMm)) {
      return StrokeDashPreset.dashDot;
    }
    return StrokeDashPreset.custom;
  }
}

/// Compositing blend modes supported per object, layer, and appearance entry.
enum VectorBlendMode {
  normal,
  multiply,
  screen,
  overlay,
  darken,
  lighten,
  difference;

  String get svgCssName => name;
}

/// Gradient geometry type (linear or radial).
enum VectorGradientType {
  linear,
  radial;
}

/// Color stop belonging to a [VectorGradient].
class GradientStop {
  const GradientStop({
    required this.offset,
    required this.argb,
    required this.brotherIndex,
  });

  final double offset;
  final int argb;
  final int brotherIndex;

  int get r => (argb >> 16) & 0xFF;
  int get g => (argb >> 8) & 0xFF;
  int get b => argb & 0xFF;

  String get hex {
    String h(int v) => (v & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#${h(r)}${h(g)}${h(b)}';
  }

  GradientStop copyWith({
    double? offset,
    int? argb,
    int? brotherIndex,
  }) =>
      GradientStop(
        offset: (offset ?? this.offset).clamp(0.0, 1.0),
        argb: argb ?? this.argb,
        brotherIndex: (brotherIndex ?? this.brotherIndex).clamp(1, 64),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'offset': offset,
        'argb': argb,
        'brotherIndex': brotherIndex,
      };

  factory GradientStop.fromJson(Map<String, dynamic> json) {
    final argb = _readInt(json['argb'], 0xFF000000);
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    return GradientStop(
      offset: _readDouble(json['offset'], 0.0).clamp(0.0, 1.0),
      argb: argb,
      brotherIndex: _readInt(
        json['brotherIndex'],
        ThreadCharts.findNearestBrotherIndexLab(r, g, b),
      ).clamp(1, 64),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is GradientStop &&
          (other.offset - offset).abs() < 1e-4 &&
          other.argb == argb &&
          other.brotherIndex == brotherIndex);

  @override
  int get hashCode => Object.hash((offset * 1000).round(), argb, brotherIndex);
}

/// Linear or radial gradient fill definition with stitch-quantization helper.
class VectorGradient {
  const VectorGradient({
    this.type = VectorGradientType.linear,
    this.angleDeg = 0.0,
    this.centerX = 0.5,
    this.centerY = 0.5,
    this.radius = 0.5,
    required this.stops,
  });

  final VectorGradientType type;
  final double angleDeg;
  final double centerX;
  final double centerY;
  final double radius;
  final List<GradientStop> stops;

  List<GradientStop> get sortedStops {
    final copy = List<GradientStop>.from(stops);
    copy.sort((a, b) => a.offset.compareTo(b.offset));
    return copy;
  }

  /// Samples the interpolated RGB color at [t] in `[0, 1]`.
  int sampleArgb(double t) {
    final s = sortedStops;
    if (s.isEmpty) return 0xFF000000;
    if (s.length == 1 || t <= s.first.offset) return s.first.argb;
    if (t >= s.last.offset) return s.last.argb;
    for (var i = 0; i < s.length - 1; i++) {
      final a = s[i];
      final b = s[i + 1];
      if (t >= a.offset && t <= b.offset) {
        final span = b.offset - a.offset;
        final frac = span <= 1e-6 ? 0.0 : (t - a.offset) / span;
        final r = (a.r + (b.r - a.r) * frac).round().clamp(0, 255);
        final g = (a.g + (b.g - a.g) * frac).round().clamp(0, 255);
        final bl = (a.b + (b.b - a.b) * frac).round().clamp(0, 255);
        return 0xFF000000 | (r << 16) | (g << 8) | bl;
      }
    }
    return s.last.argb;
  }

  /// Quantizes smooth gradient stops into [bands] discrete embroidery thread stops.
  List<GradientStop> quantizeStopsToBands(int bands) {
    final count = bands.clamp(2, 8);
    return List<GradientStop>.generate(count, (i) {
      final t = count == 1 ? 0.0 : i / (count - 1);
      final argb = sampleArgb(t);
      final r = (argb >> 16) & 0xFF;
      final g = (argb >> 8) & 0xFF;
      final b = argb & 0xFF;
      final bi = ThreadCharts.findNearestBrotherIndexLab(r, g, b);
      final bc = BrotherPalette.byIndex(bi);
      return GradientStop(
        offset: t,
        argb: bc.argb,
        brotherIndex: bi,
      );
    }, growable: false);
  }

  VectorGradient copyWith({
    VectorGradientType? type,
    double? angleDeg,
    double? centerX,
    double? centerY,
    double? radius,
    List<GradientStop>? stops,
  }) =>
      VectorGradient(
        type: type ?? this.type,
        angleDeg: angleDeg ?? this.angleDeg,
        centerX: (centerX ?? this.centerX).clamp(0.0, 1.0),
        centerY: (centerY ?? this.centerY).clamp(0.0, 1.0),
        radius: (radius ?? this.radius).clamp(0.05, 2.0),
        stops: stops ?? this.stops,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': type.name,
        'angleDeg': angleDeg,
        'centerX': centerX,
        'centerY': centerY,
        'radius': radius,
        'stops': stops.map((s) => s.toJson()).toList(growable: false),
      };

  factory VectorGradient.fromJson(Map<String, dynamic> json) {
    final rawStops = json['stops'];
    final stops = rawStops is List
        ? rawStops
            .whereType<Map<String, dynamic>>()
            .map(GradientStop.fromJson)
            .toList(growable: false)
        : const <GradientStop>[
            GradientStop(offset: 0.0, argb: 0xFF000000, brotherIndex: 20),
            GradientStop(offset: 1.0, argb: 0xFFFFFFFF, brotherIndex: 29),
          ];
    return VectorGradient(
      type: _readEnumByName(
        json['type'],
        VectorGradientType.values,
        VectorGradientType.linear,
      ),
      angleDeg: _readDouble(json['angleDeg'], 0.0),
      centerX: _readDouble(json['centerX'], 0.5).clamp(0.0, 1.0),
      centerY: _readDouble(json['centerY'], 0.5).clamp(0.0, 1.0),
      radius: _readDouble(json['radius'], 0.5).clamp(0.05, 2.0),
      stops: stops.length >= 2
          ? stops
          : const <GradientStop>[
              GradientStop(offset: 0.0, argb: 0xFF000000, brotherIndex: 20),
              GradientStop(offset: 1.0, argb: 0xFFFFFFFF, brotherIndex: 29),
            ],
    );
  }
}

/// Kind of layer entry in a multi-fill / multi-stroke appearance stack.
enum AppearanceEntryKind {
  fill,
  stroke;
}

/// Single ordered fill or stroke entry inside an object's appearance stack.
class AppearanceStackEntry {
  const AppearanceStackEntry({
    required this.id,
    required this.kind,
    this.visible = true,
    required this.colorArgb,
    required this.brotherIndex,
    this.opacity = 1.0,
    this.blendMode = VectorBlendMode.normal,
    this.gradient,
    this.strokeWidthMm = 0.8,
    this.strokeCap = VectorStrokeCap.round,
    this.strokeJoin = VectorStrokeJoin.round,
    this.strokeAlign = VectorStrokeAlign.center,
    this.dashPattern = const <double>[],
    this.linkedSwatchId,
  });

  final String id;
  final AppearanceEntryKind kind;
  final bool visible;
  final int colorArgb;
  final int brotherIndex;
  final double opacity;
  final VectorBlendMode blendMode;
  final VectorGradient? gradient;
  final double strokeWidthMm;
  final VectorStrokeCap strokeCap;
  final VectorStrokeJoin strokeJoin;
  final VectorStrokeAlign strokeAlign;
  final List<double> dashPattern;
  final String? linkedSwatchId;

  AppearanceStackEntry copyWith({
    String? id,
    AppearanceEntryKind? kind,
    bool? visible,
    int? colorArgb,
    int? brotherIndex,
    double? opacity,
    VectorBlendMode? blendMode,
    Object? gradient = _unset,
    double? strokeWidthMm,
    VectorStrokeCap? strokeCap,
    VectorStrokeJoin? strokeJoin,
    VectorStrokeAlign? strokeAlign,
    List<double>? dashPattern,
    Object? linkedSwatchId = _unset,
  }) =>
      AppearanceStackEntry(
        id: id ?? this.id,
        kind: kind ?? this.kind,
        visible: visible ?? this.visible,
        colorArgb: colorArgb ?? this.colorArgb,
        brotherIndex: (brotherIndex ?? this.brotherIndex).clamp(1, 64),
        opacity: (opacity ?? this.opacity).clamp(0.0, 1.0),
        blendMode: blendMode ?? this.blendMode,
        gradient: identical(gradient, _unset)
            ? this.gradient
            : gradient as VectorGradient?,
        strokeWidthMm: (strokeWidthMm ?? this.strokeWidthMm).clamp(0.1, 20.0),
        strokeCap: strokeCap ?? this.strokeCap,
        strokeJoin: strokeJoin ?? this.strokeJoin,
        strokeAlign: strokeAlign ?? this.strokeAlign,
        dashPattern: dashPattern ?? this.dashPattern,
        linkedSwatchId: identical(linkedSwatchId, _unset)
            ? this.linkedSwatchId
            : linkedSwatchId as String?,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.name,
        'visible': visible,
        'colorArgb': colorArgb,
        'brotherIndex': brotherIndex,
        'opacity': opacity,
        'blendMode': blendMode.name,
        if (gradient != null) 'gradient': gradient!.toJson(),
        'strokeWidthMm': strokeWidthMm,
        'strokeCap': strokeCap.name,
        'strokeJoin': strokeJoin.name,
        'strokeAlign': strokeAlign.name,
        if (dashPattern.isNotEmpty) 'dashPattern': dashPattern,
        if (linkedSwatchId != null) 'linkedSwatchId': linkedSwatchId,
      };

  factory AppearanceStackEntry.fromJson(Map<String, dynamic> json) {
    final argb = _readInt(json['colorArgb'], 0xFF000000);
    final r = (argb >> 16) & 0xFF;
    final g = (argb >> 8) & 0xFF;
    final b = argb & 0xFF;
    final rawDash = json['dashPattern'];
    final dashPattern = rawDash is List
        ? rawDash
            .whereType<num>()
            .map((n) => n.toDouble())
            .where((v) => v.isFinite && v > 0)
            .toList(growable: false)
        : const <double>[];
    return AppearanceStackEntry(
      id: json['id'] is String ? json['id'] as String : 'ap_1',
      kind: _readEnumByName(
        json['kind'],
        AppearanceEntryKind.values,
        AppearanceEntryKind.fill,
      ),
      visible: _readBool(json['visible'], true),
      colorArgb: argb,
      brotherIndex: _readInt(
        json['brotherIndex'],
        ThreadCharts.findNearestBrotherIndexLab(r, g, b),
      ).clamp(1, 64),
      opacity: _readDouble(json['opacity'], 1.0).clamp(0.0, 1.0),
      blendMode: _readEnumByName(
        json['blendMode'],
        VectorBlendMode.values,
        VectorBlendMode.normal,
      ),
      gradient: json['gradient'] is Map<String, dynamic>
          ? VectorGradient.fromJson(json['gradient'] as Map<String, dynamic>)
          : null,
      strokeWidthMm: _readDouble(json['strokeWidthMm'], 0.8).clamp(0.1, 20.0),
      strokeCap: _readEnumByName(
        json['strokeCap'],
        VectorStrokeCap.values,
        VectorStrokeCap.round,
      ),
      strokeJoin: _readEnumByName(
        json['strokeJoin'],
        VectorStrokeJoin.values,
        VectorStrokeJoin.round,
      ),
      strokeAlign: _readEnumByName(
        json['strokeAlign'],
        VectorStrokeAlign.values,
        VectorStrokeAlign.center,
      ),
      dashPattern: dashPattern,
      linkedSwatchId: json['linkedSwatchId'] is String
          ? json['linkedSwatchId'] as String
          : null,
    );
  }
}

/// Hierarchical layer / sublayer node in Vector mode supporting color tags,
/// visibility, lock, expansion state, opacity, and blend mode.
class StudioLayer {
  const StudioLayer({
    required this.id,
    required this.name,
    this.parentLayerId,
    this.colorTagArgb = 0xFF3B82F6,
    this.visible = true,
    this.locked = false,
    this.expanded = true,
    this.opacity = 1.0,
    this.blendMode = VectorBlendMode.normal,
  });

  final String id;
  final String name;
  final String? parentLayerId;
  final int colorTagArgb;
  final bool visible;
  final bool locked;
  final bool expanded;
  final double opacity;
  final VectorBlendMode blendMode;

  StudioLayer copyWith({
    String? id,
    String? name,
    Object? parentLayerId = _unset,
    int? colorTagArgb,
    bool? visible,
    bool? locked,
    bool? expanded,
    double? opacity,
    VectorBlendMode? blendMode,
  }) =>
      StudioLayer(
        id: id ?? this.id,
        name: name ?? this.name,
        parentLayerId: identical(parentLayerId, _unset)
            ? this.parentLayerId
            : parentLayerId as String?,
        colorTagArgb: colorTagArgb ?? this.colorTagArgb,
        visible: visible ?? this.visible,
        locked: locked ?? this.locked,
        expanded: expanded ?? this.expanded,
        opacity: (opacity ?? this.opacity).clamp(0.0, 1.0),
        blendMode: blendMode ?? this.blendMode,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        if (parentLayerId != null) 'parentLayerId': parentLayerId,
        'colorTagArgb': colorTagArgb,
        'visible': visible,
        'locked': locked,
        'expanded': expanded,
        if (opacity < 0.999) 'opacity': opacity,
        if (blendMode != VectorBlendMode.normal) 'blendMode': blendMode.name,
      };

  factory StudioLayer.fromJson(Map<String, dynamic> json) => StudioLayer(
        id: json['id'] is String ? json['id'] as String : 'layer_1',
        name: json['name'] is String ? json['name'] as String : 'Layer',
        parentLayerId: json['parentLayerId'] is String
            ? json['parentLayerId'] as String
            : null,
        colorTagArgb: _readInt(json['colorTagArgb'], 0xFF3B82F6),
        visible: _readBool(json['visible'], true),
        locked: _readBool(json['locked'], false),
        expanded: _readBool(json['expanded'], true),
        opacity: _readDouble(json['opacity'], 1.0).clamp(0.0, 1.0),
        blendMode: _readEnumByName(
          json['blendMode'],
          VectorBlendMode.values,
          VectorBlendMode.normal,
        ),
      );
}

/// Independent artboard / embroidery hoop frame inside a multi-hoop document.
class StudioArtboard {
  const StudioArtboard({
    required this.id,
    required this.name,
    this.xMm = 0.0,
    this.yMm = 0.0,
    required this.widthMm,
    required this.heightMm,
  });

  final String id;
  final String name;
  final double xMm;
  final double yMm;
  final double widthMm;
  final double heightMm;

  double get minX => xMm - widthMm * 0.5;
  double get maxX => xMm + widthMm * 0.5;
  double get minY => yMm - heightMm * 0.5;
  double get maxY => yMm + heightMm * 0.5;

  StudioArtboard copyWith({
    String? id,
    String? name,
    double? xMm,
    double? yMm,
    double? widthMm,
    double? heightMm,
  }) =>
      StudioArtboard(
        id: id ?? this.id,
        name: name ?? this.name,
        xMm: xMm ?? this.xMm,
        yMm: yMm ?? this.yMm,
        widthMm: (widthMm ?? this.widthMm).clamp(20.0, 500.0),
        heightMm: (heightMm ?? this.heightMm).clamp(20.0, 500.0),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'xMm': xMm,
        'yMm': yMm,
        'widthMm': widthMm,
        'heightMm': heightMm,
      };

  factory StudioArtboard.fromJson(Map<String, dynamic> json) => StudioArtboard(
        id: json['id'] is String ? json['id'] as String : 'ab_1',
        name: json['name'] is String ? json['name'] as String : 'Artboard 1',
        xMm: _readDouble(json['xMm'], 0.0),
        yMm: _readDouble(json['yMm'], 0.0),
        widthMm: _readDouble(json['widthMm'], 100.0).clamp(20.0, 500.0),
        heightMm: _readDouble(json['heightMm'], 100.0).clamp(20.0, 500.0),
      );
}

/// Custom draggable ruler guide stored in hoop-millimeter coordinates.
class RulerGuide {
  const RulerGuide({
    required this.id,
    required this.isHorizontal,
    required this.coordHoopMm,
  });

  final String id;
  final bool isHorizontal;
  final double coordHoopMm;

  RulerGuide copyWith({
    String? id,
    bool? isHorizontal,
    double? coordHoopMm,
  }) =>
      RulerGuide(
        id: id ?? this.id,
        isHorizontal: isHorizontal ?? this.isHorizontal,
        coordHoopMm: coordHoopMm ?? this.coordHoopMm,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'isHorizontal': isHorizontal,
        'coordHoopMm': coordHoopMm,
      };

  factory RulerGuide.fromJson(Map<String, dynamic> json) => RulerGuide(
        id: json['id'] is String ? json['id'] as String : 'guide_1',
        isHorizontal: _readBool(json['isHorizontal'], true),
        coordHoopMm: _readDouble(json['coordHoopMm'], 0.0),
      );
}

/// Versioned, self-contained JSON project document (`.ostitch`) preserving
/// design metadata, machine preset, placement transforms, and every editable
/// [StudioItem] including geometry, holes, satin rails, colors, visibility,
/// soft-deleted state, lock flag, and stitch parameters.
class StudioProjectDocument {
  const StudioProjectDocument({
    this.version = ostitchSchemaVersion,
    required this.designLabel,
    required this.machinePresetId,
    this.customHoopWidthMm,
    this.customHoopHeightMm,
    required this.baseWidthMm,
    required this.baseHeightMm,
    required this.baseCenterX,
    required this.baseCenterY,
    required this.targetWidthMm,
    required this.targetHeightMm,
    this.lockAspectRatio = true,
    required this.offsetXMm,
    required this.offsetYMm,
    required this.rotationDeg,
    required this.items,
    this.activeThreadBrand = ThreadBrand.brother,
    this.activeFabricPresetId,
    this.colorways = const [],
    this.activeColorwayId,
    this.documentSwatches = const [],
    this.layers = const [],
    this.artboards = const [],
    this.activeArtboardId,
    this.guides = const [],
  });

  final int version;
  final String designLabel;
  final String machinePresetId;
  final double? customHoopWidthMm;
  final double? customHoopHeightMm;
  final double baseWidthMm;
  final double baseHeightMm;
  final double baseCenterX;
  final double baseCenterY;
  final double targetWidthMm;
  final double targetHeightMm;
  final bool lockAspectRatio;
  final double offsetXMm;
  final double offsetYMm;
  final double rotationDeg;
  final List<StudioItem> items;
  final ThreadBrand activeThreadBrand;
  final FabricPresetId? activeFabricPresetId;
  final List<StudioColorway> colorways;
  final String? activeColorwayId;
  final List<DocumentSwatch> documentSwatches;
  final List<StudioLayer> layers;
  final List<StudioArtboard> artboards;
  final String? activeArtboardId;
  final List<RulerGuide> guides;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'format': ostitchFormatId,
      'version': version,
      'designLabel': designLabel,
      'machinePresetId': machinePresetId,
      if (customHoopWidthMm != null) 'customHoopWidthMm': customHoopWidthMm,
      if (customHoopHeightMm != null) 'customHoopHeightMm': customHoopHeightMm,
      'baseWidthMm': baseWidthMm,
      'baseHeightMm': baseHeightMm,
      'baseCenterX': baseCenterX,
      'baseCenterY': baseCenterY,
      'targetWidthMm': targetWidthMm,
      'targetHeightMm': targetHeightMm,
      'lockAspectRatio': lockAspectRatio,
      'designOffset': <String, double>{
        'x': offsetXMm,
        'y': offsetYMm,
      },
      'designRotation': rotationDeg,
      'activeThreadBrand': activeThreadBrand.id,
      if (activeFabricPresetId != null)
        'activeFabricPresetId': activeFabricPresetId!.name,
      if (colorways.isNotEmpty)
        'colorways': colorways.map((c) => c.toJson()).toList(growable: false),
      if (activeColorwayId != null) 'activeColorwayId': activeColorwayId,
      if (documentSwatches.isNotEmpty)
        'documentSwatches':
            documentSwatches.map((s) => s.toJson()).toList(growable: false),
      if (layers.isNotEmpty)
        'layers': layers.map((l) => l.toJson()).toList(growable: false),
      if (artboards.isNotEmpty)
        'artboards': artboards.map((a) => a.toJson()).toList(growable: false),
      if (activeArtboardId != null) 'activeArtboardId': activeArtboardId,
      if (guides.isNotEmpty)
        'guides': guides.map((g) => g.toJson()).toList(growable: false),
      'items': items.map(_studioItemToJson).toList(growable: false),
    };
  }

  String toJsonString() =>
      const JsonEncoder.withIndent('  ').convert(toJson());

  factory StudioProjectDocument.fromJson(Map<String, dynamic> json) {
    final format = json['format'];
    if (format != null && format != ostitchFormatId) {
      throw FormatException('Unsupported project format: $format');
    }
    final rawVersion = json['version'];
    if (rawVersion is! int ||
        rawVersion < 1 ||
        rawVersion > ostitchSchemaVersion) {
      throw UnsupportedProjectVersionException(
        foundVersion: rawVersion is int ? rawVersion : null,
        maxSupportedVersion: ostitchSchemaVersion,
        message: 'Unsupported .ostitch schema version: $rawVersion',
      );
    }

    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('Project JSON missing items list');
    }
    final items = rawItems
        .map((e) {
          if (e is! Map<String, dynamic>) {
            throw const FormatException('Invalid item entry in project JSON');
          }
          return _studioItemFromJson(e);
        })
        .toList(growable: false);

    final bounds = computeObjectsBounds(
      items.map((i) => i.baseObject).toList(growable: false),
    );
    final computedW = math.max(0.0, bounds.maxX - bounds.minX);
    final computedH = math.max(0.0, bounds.maxY - bounds.minY);
    final computedCx = (bounds.minX + bounds.maxX) * 0.5;
    final computedCy = (bounds.minY + bounds.maxY) * 0.5;

    final baseWidthMm = _readDouble(json['baseWidthMm'], computedW);
    final baseHeightMm = _readDouble(json['baseHeightMm'], computedH);
    final baseCenterX = _readDouble(json['baseCenterX'], computedCx);
    final baseCenterY = _readDouble(json['baseCenterY'], computedCy);

    final targetWidthMm = _readDouble(
      json['targetWidthMm'],
      baseWidthMm > 0 ? baseWidthMm : MachinePresets.defaultPreset.safeDefaultTargetWidthMm,
    ).clamp(5.0, 360.0);
    final targetHeightMm = _readDouble(
      json['targetHeightMm'],
      baseHeightMm > 0 ? baseHeightMm : targetWidthMm,
    ).clamp(5.0, 360.0);

    final offsetMap = json['designOffset'];
    final offsetXMm = offsetMap is Map
        ? _readDouble(offsetMap['x'], 0.0)
        : 0.0;
    final offsetYMm = offsetMap is Map
        ? _readDouble(offsetMap['y'], 0.0)
        : 0.0;

    final rawColorways = json['colorways'];
    final colorways = rawColorways is List
        ? rawColorways
            .whereType<Map<String, dynamic>>()
            .map(StudioColorway.fromJson)
            .toList(growable: false)
        : const <StudioColorway>[];
    final rawSwatches = json['documentSwatches'];
    final documentSwatches = rawSwatches is List
        ? rawSwatches
            .whereType<Map<String, dynamic>>()
            .map(DocumentSwatch.fromJson)
            .toList(growable: false)
        : const <DocumentSwatch>[];
    final rawLayers = json['layers'];
    final layers = rawLayers is List
        ? rawLayers
            .whereType<Map<String, dynamic>>()
            .map(StudioLayer.fromJson)
            .toList(growable: false)
        : const <StudioLayer>[];
    final rawArtboards = json['artboards'];
    final artboards = rawArtboards is List
        ? rawArtboards
            .whereType<Map<String, dynamic>>()
            .map(StudioArtboard.fromJson)
            .toList(growable: false)
        : const <StudioArtboard>[];
    final rawGuides = json['guides'];
    final guides = rawGuides is List
        ? rawGuides
            .whereType<Map<String, dynamic>>()
            .map(RulerGuide.fromJson)
            .toList(growable: false)
        : const <RulerGuide>[];

    return StudioProjectDocument(
      version: rawVersion,
      designLabel: sanitizeDesignLabel(
        json['designLabel'] is String ? json['designLabel'] as String : 'OPEN_STITCH',
      ),
      machinePresetId: json['machinePresetId'] is String
          ? json['machinePresetId'] as String
          : MachinePresets.defaultPreset.id,
      customHoopWidthMm: _readNullableDouble(json['customHoopWidthMm']),
      customHoopHeightMm: _readNullableDouble(json['customHoopHeightMm']),
      baseWidthMm: baseWidthMm,
      baseHeightMm: baseHeightMm,
      baseCenterX: baseCenterX,
      baseCenterY: baseCenterY,
      targetWidthMm: targetWidthMm,
      targetHeightMm: targetHeightMm,
      lockAspectRatio: _readBool(json['lockAspectRatio'], true),
      offsetXMm: offsetXMm.clamp(-200.0, 200.0),
      offsetYMm: offsetYMm.clamp(-200.0, 200.0),
      rotationDeg: _readDouble(json['designRotation'], 0.0) % 360.0,
      items: items,
      activeThreadBrand: ThreadBrand.fromId(json['activeThreadBrand'] as String?),
      activeFabricPresetId:
          FabricPresetId.fromId(json['activeFabricPresetId'] as String?),
      colorways: colorways,
      activeColorwayId: json['activeColorwayId'] is String
          ? json['activeColorwayId'] as String
          : null,
      documentSwatches: documentSwatches,
      layers: layers,
      artboards: artboards,
      activeArtboardId: json['activeArtboardId'] is String
          ? json['activeArtboardId'] as String
          : null,
      guides: guides,
    );
  }

  factory StudioProjectDocument.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Project JSON root must be an object');
    }
    return StudioProjectDocument.fromJson(decoded);
  }
}

double _readDouble(dynamic value, double fallback) {
  if (value is num && value.isFinite) return value.toDouble();
  return fallback;
}

double? _readNullableDouble(dynamic value) {
  if (value is num && value.isFinite) return value.toDouble();
  return null;
}

int _readInt(dynamic value, int fallback) {
  if (value is int) return value;
  if (value is num && value.isFinite) return value.round();
  return fallback;
}

bool _readBool(dynamic value, bool fallback) {
  if (value is bool) return value;
  return fallback;
}

T _readEnumByName<T extends Enum>(
  dynamic value,
  List<T> values,
  T fallback,
) {
  if (value is String) {
    for (final v in values) {
      if (v.name == value) return v;
    }
  }
  return fallback;
}

List<double> _pointToJson(Point2D p) => <double>[p.x, p.y];

Point2D _pointFromJson(dynamic value) {
  if (value is List && value.length >= 2) {
    return Point2D(
      x: _readDouble(value[0], 0.0),
      y: _readDouble(value[1], 0.0),
    );
  }
  if (value is Map) {
    return Point2D(
      x: _readDouble(value['x'], 0.0),
      y: _readDouble(value['y'], 0.0),
    );
  }
  throw const FormatException('Invalid point in project JSON');
}

List<List<double>> _ringToJson(List<Point2D> pts) =>
    pts.map(_pointToJson).toList(growable: false);

List<Point2D> _ringFromJson(dynamic value) {
  if (value is! List) return const [];
  return value.map(_pointFromJson).toList(growable: false);
}

Map<String, dynamic> _polygonToJson(Polygon2D poly) => <String, dynamic>{
      'outer': _ringToJson(poly.outer),
      'holes': poly.holes
          .map((h) => _ringToJson(h.points))
          .toList(growable: false),
      'areaMm2': poly.areaMm2,
    };

Polygon2D _polygonFromJson(dynamic value) {
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid polygon in project JSON');
  }
  final outer = _ringFromJson(value['outer']);
  final rawHoles = value['holes'];
  final holes = rawHoles is List
      ? rawHoles
          .map((h) => Ring2D(points: _ringFromJson(h)))
          .toList(growable: false)
      : const <Ring2D>[];
  final areaMm2 = _readDouble(value['areaMm2'], computeRingAreaMm2(outer));
  return Polygon2D(outer: outer, holes: holes, areaMm2: areaMm2);
}

Map<String, dynamic> _satinRailsToJson(SatinRails sr) => <String, dynamic>{
      'railA': _ringToJson(sr.railA),
      'railB': _ringToJson(sr.railB),
      'rungs': sr.rungs
          .map((r) => _ringToJson(r.points))
          .toList(growable: false),
      'reverseMode': sr.reverseMode.name,
    };

SatinRails? _satinRailsFromJson(dynamic value) {
  if (value == null) return null;
  if (value is! Map<String, dynamic>) {
    throw const FormatException('Invalid satinRails in project JSON');
  }
  final rawRungs = value['rungs'];
  final rungs = rawRungs is List
      ? rawRungs
          .map((r) => Ring2D(points: _ringFromJson(r)))
          .toList(growable: false)
      : const <Ring2D>[];
  return SatinRails(
    railA: _ringFromJson(value['railA']),
    railB: _ringFromJson(value['railB']),
    rungs: rungs,
    reverseMode: _readEnumByName(
      value['reverseMode'],
      ReverseRailsMode.values,
      ReverseRailsMode.automatic,
    ),
  );
}

Map<String, dynamic> _stitchParamsToJson(StitchParams p) => <String, dynamic>{
      'angleDeg': p.angleDeg,
      'rowSpacingMm': p.rowSpacingMm,
      'maxStitchLengthMm': p.maxStitchLengthMm,
      'staggers': p.staggers,
      'pullCompMm': p.pullCompMm,
      'pullCompPercent': p.pullCompPercent,
      'expandMm': p.expandMm,
      'underpath': p.underpath,
      'gapFillRows': p.gapFillRows,
      'edgeRunUnderlay': p.edgeRunUnderlay,
      'tatamiUnderlay': p.tatamiUnderlay,
      'tatamiUnderlayInsetMm': p.tatamiUnderlayInsetMm,
      'tatamiUnderlaySpacingMm': p.tatamiUnderlaySpacingMm,
      'tatamiUnderlayAngleOffsetDeg': p.tatamiUnderlayAngleOffsetDeg,
      'runningStitchLengthMm': p.runningStitchLengthMm,
      'runningStitchToleranceMm': p.runningStitchToleranceMm,
      'satinMethod': p.satinMethod.name,
      'satinWidthMm': p.satinWidthMm,
      'satinSpacingMm': p.satinSpacingMm,
      'satinPushCompMm': p.satinPushCompMm,
      'satinPullCompMm': p.satinPullCompMm,
      'satinPullCompPercent': p.satinPullCompPercent,
      'satinMaxStitchLengthMm': p.satinMaxStitchLengthMm,
      'satinSplitMethod': p.satinSplitMethod.name,
      'satinShortStitchDistanceMm': p.satinShortStitchDistanceMm,
      'satinShortStitchInsetPercent': p.satinShortStitchInsetPercent,
      'satinCenterWalkUnderlay': p.satinCenterWalkUnderlay,
      'satinContourUnderlay': p.satinContourUnderlay,
      'satinZigzagUnderlay': p.satinZigzagUnderlay,
      'satinContourInsetMm': p.satinContourInsetMm,
      'satinZigzagSpacingMm': p.satinZigzagSpacingMm,
      'lockStitches': p.lockStitches,
      'beanRepeats': p.beanRepeats,
    };

StitchParams _stitchParamsFromJson(dynamic value) {
  final d = defaultStitchParams();
  if (value is! Map<String, dynamic>) return d;
  return StitchParams(
    angleDeg: _readDouble(value['angleDeg'], d.angleDeg),
    rowSpacingMm: _readDouble(value['rowSpacingMm'], d.rowSpacingMm),
    maxStitchLengthMm:
        _readDouble(value['maxStitchLengthMm'], d.maxStitchLengthMm),
    staggers: _readInt(value['staggers'], d.staggers),
    pullCompMm: _readDouble(value['pullCompMm'], d.pullCompMm),
    pullCompPercent: _readDouble(value['pullCompPercent'], d.pullCompPercent),
    expandMm: _readDouble(value['expandMm'], d.expandMm),
    underpath: _readBool(value['underpath'], d.underpath),
    gapFillRows: _readInt(value['gapFillRows'], d.gapFillRows),
    edgeRunUnderlay: _readBool(value['edgeRunUnderlay'], d.edgeRunUnderlay),
    tatamiUnderlay: _readBool(value['tatamiUnderlay'], d.tatamiUnderlay),
    tatamiUnderlayInsetMm:
        _readDouble(value['tatamiUnderlayInsetMm'], d.tatamiUnderlayInsetMm),
    tatamiUnderlaySpacingMm: _readDouble(
      value['tatamiUnderlaySpacingMm'],
      d.tatamiUnderlaySpacingMm,
    ),
    tatamiUnderlayAngleOffsetDeg: _readDouble(
      value['tatamiUnderlayAngleOffsetDeg'],
      d.tatamiUnderlayAngleOffsetDeg,
    ),
    runningStitchLengthMm:
        _readDouble(value['runningStitchLengthMm'], d.runningStitchLengthMm),
    runningStitchToleranceMm: _readDouble(
      value['runningStitchToleranceMm'],
      d.runningStitchToleranceMm,
    ),
    satinMethod: _readEnumByName(
      value['satinMethod'],
      SatinMethod.values,
      d.satinMethod,
    ),
    satinWidthMm: _readDouble(value['satinWidthMm'], d.satinWidthMm),
    satinSpacingMm: _readDouble(value['satinSpacingMm'], d.satinSpacingMm),
    satinPushCompMm: _readDouble(value['satinPushCompMm'], d.satinPushCompMm),
    satinPullCompMm: _readDouble(value['satinPullCompMm'], d.satinPullCompMm),
    satinPullCompPercent:
        _readDouble(value['satinPullCompPercent'], d.satinPullCompPercent),
    satinMaxStitchLengthMm:
        _readDouble(value['satinMaxStitchLengthMm'], d.satinMaxStitchLengthMm),
    satinSplitMethod: _readEnumByName(
      value['satinSplitMethod'],
      SatinSplitMethod.values,
      d.satinSplitMethod,
    ),
    satinShortStitchDistanceMm: _readDouble(
      value['satinShortStitchDistanceMm'],
      d.satinShortStitchDistanceMm,
    ),
    satinShortStitchInsetPercent: _readDouble(
      value['satinShortStitchInsetPercent'],
      d.satinShortStitchInsetPercent,
    ),
    satinCenterWalkUnderlay:
        _readBool(value['satinCenterWalkUnderlay'], d.satinCenterWalkUnderlay),
    satinContourUnderlay:
        _readBool(value['satinContourUnderlay'], d.satinContourUnderlay),
    satinZigzagUnderlay:
        _readBool(value['satinZigzagUnderlay'], d.satinZigzagUnderlay),
    satinContourInsetMm:
        _readDouble(value['satinContourInsetMm'], d.satinContourInsetMm),
    satinZigzagSpacingMm:
        _readDouble(value['satinZigzagSpacingMm'], d.satinZigzagSpacingMm),
    lockStitches: _readBool(value['lockStitches'], d.lockStitches),
    beanRepeats: _readInt(value['beanRepeats'], d.beanRepeats),
  );
}

Map<String, dynamic> _studioItemToJson(StudioItem item) {
  final o = item.baseObject;
  return <String, dynamic>{
    'id': o.id,
    'brotherIndex': o.brotherIndex,
    'brotherName': o.brotherName,
    'colorR': o.colorR,
    'colorG': o.colorG,
    'colorB': o.colorB,
    'visible': o.visible,
    'excluded': item.excluded,
    'locked': item.locked,
    if (item.groupId != null) 'groupId': item.groupId,
    if (item.layerId != null) 'layerId': item.layerId,
    if (item.bezierPath != null) 'bezierPath': item.bezierPath!.toJson(),
    if (item.textMeta != null) 'textMeta': item.textMeta!.toJson(),
    if (item.rectMeta != null) 'rectMeta': item.rectMeta!.toJson(),
    if (item.threadBrand != ThreadBrand.brother)
      'threadBrand': item.threadBrand.id,
    if (item.threadCode != null) 'threadCode': item.threadCode,
    if (item.threadName != null) 'threadName': item.threadName,
    if (item.fabricPresetId != null)
      'fabricPresetId': item.fabricPresetId!.name,
    'hasFill': item.hasFill,
    if (item.strokeColorIndex != null)
      'strokeColorIndex': item.strokeColorIndex,
    'strokeWidthMm': item.strokeWidthMm,
    if (item.strokeCap != VectorStrokeCap.round)
      'strokeCap': item.strokeCap.name,
    if (item.strokeJoin != VectorStrokeJoin.round)
      'strokeJoin': item.strokeJoin.name,
    if (item.strokeAlign != VectorStrokeAlign.center)
      'strokeAlign': item.strokeAlign.name,
    if (item.strokeDashPattern.isNotEmpty)
      'strokeDashPattern': item.strokeDashPattern,
    if (item.opacity < 0.999) 'opacity': item.opacity,
    if (item.blendMode != VectorBlendMode.normal)
      'blendMode': item.blendMode.name,
    if (item.fillGradient != null)
      'fillGradient': item.fillGradient!.toJson(),
    if (item.appearanceStack.isNotEmpty)
      'appearanceStack':
          item.appearanceStack.map((e) => e.toJson()).toList(growable: false),
    if (item.linkedSwatchId != null) 'linkedSwatchId': item.linkedSwatchId,
    'isDarkOutline': o.isDarkOutline,
    'stitchType': o.stitchType.name,
    'polygons': o.polygons.map(_polygonToJson).toList(growable: false),
    'satinRails': o.satinRails == null ? null : _satinRailsToJson(o.satinRails!),
    'params': _stitchParamsToJson(o.params),
  };
}

StudioItem _studioItemFromJson(Map<String, dynamic> json) {
  final rawPolys = json['polygons'];
  final polygons = rawPolys is List
      ? rawPolys.map(_polygonFromJson).toList(growable: false)
      : const <Polygon2D>[];

  final hasFill = _readBool(json['hasFill'], true);
  final rawStrokeIdx = json['strokeColorIndex'];
  final strokeColorIndex = rawStrokeIdx is int
      ? rawStrokeIdx.clamp(1, 64)
      : (rawStrokeIdx is num && rawStrokeIdx.isFinite
          ? rawStrokeIdx.round().clamp(1, 64)
          : null);
  final strokeWidthMm = _readDouble(json['strokeWidthMm'], 0.0).clamp(0.0, 20.0);

  final obj = StudioObject(
    id: json['id'] is String ? json['id'] as String : 'obj',
    brotherIndex: _readInt(json['brotherIndex'], 20).clamp(1, 64),
    brotherName: json['brotherName'] is String
        ? json['brotherName'] as String
        : 'Black',
    colorR: _readInt(json['colorR'], 0).clamp(0, 255),
    colorG: _readInt(json['colorG'], 0).clamp(0, 255),
    colorB: _readInt(json['colorB'], 0).clamp(0, 255),
    visible: _readBool(json['visible'], true),
    isDarkOutline: _readBool(json['isDarkOutline'], false),
    stitchType: _readEnumByName(
      json['stitchType'],
      StitchType.values,
      StitchType.tatamiFill,
    ),
    polygons: polygons,
    satinRails: _satinRailsFromJson(json['satinRails']),
    params: _stitchParamsFromJson(json['params']),
    hasFill: hasFill,
    strokeColorIndex: strokeColorIndex,
    strokeWidthMm: strokeWidthMm,
  );

  return StudioItem(
    baseObject: obj,
    excluded: _readBool(json['excluded'], false),
    locked: _readBool(json['locked'], false),
    groupId: json['groupId'] is String ? json['groupId'] as String : null,
    layerId: json['layerId'] is String ? json['layerId'] as String : null,
    bezierPath: json['bezierPath'] is Map<String, dynamic>
        ? StudioBezierPath.fromJson(json['bezierPath'] as Map<String, dynamic>)
        : null,
    textMeta: json['textMeta'] is Map<String, dynamic>
        ? StudioTextMeta.fromJson(json['textMeta'] as Map<String, dynamic>)
        : null,
    rectMeta: json['rectMeta'] is Map<String, dynamic>
        ? StudioRectMeta.fromJson(json['rectMeta'] as Map<String, dynamic>)
        : null,
    threadBrand: ThreadBrand.fromId(json['threadBrand'] as String?),
    threadCode:
        json['threadCode'] is String ? json['threadCode'] as String : null,
    threadName:
        json['threadName'] is String ? json['threadName'] as String : null,
    fabricPresetId: FabricPresetId.fromId(json['fabricPresetId'] as String?),
    hasFill: hasFill,
    strokeColorIndex: strokeColorIndex,
    strokeWidthMm: strokeWidthMm,
    strokeCap: _readEnumByName(
      json['strokeCap'],
      VectorStrokeCap.values,
      VectorStrokeCap.round,
    ),
    strokeJoin: _readEnumByName(
      json['strokeJoin'],
      VectorStrokeJoin.values,
      VectorStrokeJoin.round,
    ),
    strokeAlign: _readEnumByName(
      json['strokeAlign'],
      VectorStrokeAlign.values,
      VectorStrokeAlign.center,
    ),
    strokeDashPattern: json['strokeDashPattern'] is List
        ? (json['strokeDashPattern'] as List)
            .whereType<num>()
            .map((n) => n.toDouble())
            .where((v) => v.isFinite && v > 0)
            .toList(growable: false)
        : const <double>[],
    opacity: _readDouble(json['opacity'], 1.0).clamp(0.0, 1.0),
    blendMode: _readEnumByName(
      json['blendMode'],
      VectorBlendMode.values,
      VectorBlendMode.normal,
    ),
    fillGradient: json['fillGradient'] is Map<String, dynamic>
        ? VectorGradient.fromJson(json['fillGradient'] as Map<String, dynamic>)
        : null,
    appearanceStack: json['appearanceStack'] is List
        ? (json['appearanceStack'] as List)
            .whereType<Map<String, dynamic>>()
            .map(AppearanceStackEntry.fromJson)
            .toList(growable: false)
        : const <AppearanceStackEntry>[],
    linkedSwatchId: json['linkedSwatchId'] is String
        ? json['linkedSwatchId'] as String
        : null,
  );
}

/// Active dual-mode studio workspace (non-destructive view over the same
/// live [StudioItem] document).
enum StudioWorkspaceMode {
  vector,
  stitch,
}

/// Alignment options for Vector mode transform & alignment controls.
enum VectorAlignment {
  left,
  centerHorizontal,
  right,
  top,
  centerVertical,
  bottom,
}

/// Z-order arrange actions (`Object → Arrange`).
enum ZOrderAction {
  bringToFront,
  bringForward,
  sendBackward,
  sendToBack,
}

/// Distribution options (`Object → Distribute` + Inspector).
enum VectorDistribution {
  horizontalCenters,
  horizontalSpacing,
  verticalCenters,
  verticalSpacing,
}

/// Kind of last transform recorded for `Transform Again` (`Ctrl+Alt+D`).
enum LastTransformKind {
  translate,
  scale,
  rotate,
  shear,
  duplicate,
}

/// Snapshot of the last transform applied to selected objects.
class LastTransformRecord {
  const LastTransformRecord({
    required this.kind,
    this.dx = 0.0,
    this.dy = 0.0,
    this.scaleX = 1.0,
    this.scaleY = 1.0,
    this.angleDeg = 0.0,
    this.shearXDeg = 0.0,
    this.shearYDeg = 0.0,
    this.duplicateOffsetMm = 3.0,
  });

  final LastTransformKind kind;
  final double dx;
  final double dy;
  final double scaleX;
  final double scaleY;
  final double angleDeg;
  final double shearXDeg;
  final double shearYDeg;
  final double duplicateOffsetMm;
}

/// Active interactive tool on the docked studio toolbar.
enum StudioTool {
  select,
  nodeEdit,
  boxSelect,
  eraser,
  pathEraser,
  drawBezier,
  drawPencil,
  drawRect,
  drawEllipse,
  drawPolygon,
  drawLine,
  drawArc,
  drawSpiral,
  pan,
  drawRunning,
  drawSatin,
  drawTatami,
  drawText,
  eyedropper,
  knife,
}

/// Captured appearance and embroidery style sampled by the Eyedropper tool (`I`).
class SampledStyle {
  const SampledStyle({
    required this.swatch,
    required this.hasFill,
    this.strokeColorIndex,
    required this.strokeWidthMm,
    required this.stitchType,
    required this.stitchParams,
    this.fabricPresetId,
  });

  final ThreadSwatch swatch;
  final bool hasFill;
  final int? strokeColorIndex;
  final double strokeWidthMm;
  final StitchType stitchType;
  final StitchParams stitchParams;
  final FabricPresetId? fabricPresetId;

  bool get hasStroke => strokeColorIndex != null && strokeWidthMm > 0.0;
}

/// Outcome returned when the Eyedropper tool (`I`) samples an object.
class EyedropperSampleResult {
  const EyedropperSampleResult({
    required this.sourceObjectId,
    required this.style,
    required this.appliedCount,
  });

  final String sourceObjectId;
  final SampledStyle style;
  final int appliedCount;
}

/// Generates a closed CCW/axis-aligned rectangle ring from drag corners.
List<Point2D> buildRectangleRing(
  double x0,
  double y0,
  double x1,
  double y1,
) {
  final left = math.min(x0, x1);
  final right = math.max(x0, x1);
  final top = math.min(y0, y1);
  final bottom = math.max(y0, y1);
  return <Point2D>[
    Point2D(x: left, y: top),
    Point2D(x: right, y: top),
    Point2D(x: right, y: bottom),
    Point2D(x: left, y: bottom),
  ];
}

/// Generates a closed ellipse ring inscribed in the drag bounding box.
List<Point2D> buildEllipseRing(
  double x0,
  double y0,
  double x1,
  double y1, {
  int segments = 48,
}) {
  final cx = (x0 + x1) * 0.5;
  final cy = (y0 + y1) * 0.5;
  final rx = (x1 - x0).abs() * 0.5;
  final ry = (y1 - y0).abs() * 0.5;
  final n = segments.clamp(12, 128);
  return List<Point2D>.generate(n, (i) {
    final a = -math.pi * 0.5 + (2.0 * math.pi * i) / n;
    return Point2D(x: cx + rx * math.cos(a), y: cy + ry * math.sin(a));
  }, growable: false);
}

/// Generates a closed regular polygon or star ring inscribed in the drag
/// bounding box, starting at `-pi / 2` so triangles and stars point upward.
List<Point2D> buildPolygonOrStarRing(
  double x0,
  double y0,
  double x1,
  double y1, {
  int sides = 5,
  bool star = false,
  double innerRatio = 0.45,
}) {
  final cx = (x0 + x1) * 0.5;
  final cy = (y0 + y1) * 0.5;
  final rx = (x1 - x0).abs() * 0.5;
  final ry = (y1 - y0).abs() * 0.5;
  final s = sides.clamp(3, 12);
  final ratio = innerRatio.clamp(0.20, 0.85);
  final count = star ? s * 2 : s;
  return List<Point2D>.generate(count, (i) {
    final a = -math.pi * 0.5 + (2.0 * math.pi * i) / count;
    final rScale = (star && i.isOdd) ? ratio : 1.0;
    return Point2D(
      x: cx + rx * rScale * math.cos(a),
      y: cy + ry * rScale * math.sin(a),
    );
  }, growable: false);
}

/// Editable rounded-rectangle metadata persisted in `.ostitch` v3 JSON.
class StudioRectMeta {
  const StudioRectMeta({
    required this.x,
    required this.y,
    required this.widthMm,
    required this.heightMm,
    this.cornerRadiusMm = 0.0,
  });

  final double x;
  final double y;
  final double widthMm;
  final double heightMm;
  final double cornerRadiusMm;

  double get maxCornerRadiusMm => math.max(0.0, math.min(widthMm, heightMm) * 0.5);

  StudioRectMeta copyWith({
    double? x,
    double? y,
    double? widthMm,
    double? heightMm,
    double? cornerRadiusMm,
  }) =>
      StudioRectMeta(
        x: x ?? this.x,
        y: y ?? this.y,
        widthMm: widthMm ?? this.widthMm,
        heightMm: heightMm ?? this.heightMm,
        cornerRadiusMm: cornerRadiusMm ?? this.cornerRadiusMm,
      );

  StudioRectMeta translate(double dx, double dy) =>
      copyWith(x: x + dx, y: y + dy);

  StudioRectMeta flip({
    required double pivotX,
    required double pivotY,
    required bool horizontal,
  }) =>
      horizontal
          ? copyWith(x: 2.0 * pivotX - (x + widthMm))
          : copyWith(y: 2.0 * pivotY - (y + heightMm));

  Map<String, dynamic> toJson() => <String, dynamic>{
        'x': x,
        'y': y,
        'widthMm': widthMm,
        'heightMm': heightMm,
        'cornerRadiusMm': cornerRadiusMm,
      };

  factory StudioRectMeta.fromJson(Map<String, dynamic> json) {
    return StudioRectMeta(
      x: _readDouble(json['x'], 0.0),
      y: _readDouble(json['y'], 0.0),
      widthMm: math.max(0.1, _readDouble(json['widthMm'], 10.0)),
      heightMm: math.max(0.1, _readDouble(json['heightMm'], 10.0)),
      cornerRadiusMm: math.max(0.0, _readDouble(json['cornerRadiusMm'], 0.0)),
    );
  }
}

/// Generates a closed rounded-rectangle ring (delegating to [buildRectangleRing]
/// when [cornerRadiusMm] <= `1e-4`).
List<Point2D> buildRoundedRectangleRing(
  double x0,
  double y0,
  double x1,
  double y1, {
  double cornerRadiusMm = 0.0,
  int arcStepsPerCorner = 6,
}) {
  final left = math.min(x0, x1);
  final right = math.max(x0, x1);
  final top = math.min(y0, y1);
  final bottom = math.max(y0, y1);
  final w = right - left;
  final h = bottom - top;
  final maxR = math.max(0.0, math.min(w, h) * 0.5);
  final r = cornerRadiusMm.clamp(0.0, maxR);
  if (r <= 1e-4) {
    return buildRectangleRing(x0, y0, x1, y1);
  }
  final steps = arcStepsPerCorner.clamp(2, 16);
  final pts = <Point2D>[];
  void addCorner(double cx, double cy, double startRad, double endRad) {
    for (var i = 0; i <= steps; i++) {
      final a = startRad + (endRad - startRad) * (i / steps);
      pts.add(Point2D(x: cx + r * math.cos(a), y: cy + r * math.sin(a)));
    }
  }

  // Top-right, bottom-right, bottom-left, top-left (clockwise in screen Y-down)
  addCorner(right - r, top + r, -math.pi * 0.5, 0.0);
  addCorner(right - r, bottom - r, 0.0, math.pi * 0.5);
  addCorner(left + r, bottom - r, math.pi * 0.5, math.pi);
  addCorner(left + r, top + r, math.pi, math.pi * 1.5);
  return pts;
}

/// Dispatches a vector shape primitive drag box to its millimeter ring builder.
List<Point2D> buildVectorPrimitiveRing({
  required StudioTool tool,
  required double x0,
  required double y0,
  required double x1,
  required double y1,
  int polygonSides = 5,
  bool starMode = false,
  double starInnerRatio = 0.45,
  int ellipseSegments = 48,
  double rectCornerRadiusMm = 0.0,
}) {
  return switch (tool) {
    StudioTool.drawRect => buildRoundedRectangleRing(
        x0,
        y0,
        x1,
        y1,
        cornerRadiusMm: rectCornerRadiusMm,
      ),
    StudioTool.drawEllipse =>
      buildEllipseRing(x0, y0, x1, y1, segments: ellipseSegments),
    StudioTool.drawPolygon => buildPolygonOrStarRing(
        x0,
        y0,
        x1,
        y1,
        sides: polygonSides,
        star: starMode,
        innerRatio: starInnerRatio,
      ),
    _ => const <Point2D>[],
  };
}

/// Generates an elliptical arc polyline (or closed pie wedge when [closedPie] is true).
List<Point2D> buildArcPolyline(
  double x0,
  double y0,
  double x1,
  double y1, {
  double startAngleDeg = -90.0,
  double sweepAngleDeg = 270.0,
  int segments = 48,
  bool closedPie = false,
}) {
  final cx = (x0 + x1) * 0.5;
  final cy = (y0 + y1) * 0.5;
  final rx = math.max(0.5, (x1 - x0).abs() * 0.5);
  final ry = math.max(0.5, (y1 - y0).abs() * 0.5);
  final sweep = sweepAngleDeg.clamp(-359.0, 359.0);
  final steps = segments.clamp(8, 128);
  final pts = <Point2D>[];
  if (closedPie) pts.add(Point2D(x: cx, y: cy));
  for (var i = 0; i <= steps; i++) {
    final deg = startAngleDeg + sweep * (i / steps);
    final rad = deg * math.pi / 180.0;
    pts.add(Point2D(x: cx + rx * math.cos(rad), y: cy + ry * math.sin(rad)));
  }
  return pts;
}

/// Generates an Archimedean spiral polyline inscribed in the drag bounding box.
List<Point2D> buildSpiralPolyline(
  double x0,
  double y0,
  double x1,
  double y1, {
  double turns = 3.0,
  double innerRatio = 0.08,
  int stepsPerTurn = 32,
}) {
  final cx = (x0 + x1) * 0.5;
  final cy = (y0 + y1) * 0.5;
  final rx = math.max(0.5, (x1 - x0).abs() * 0.5);
  final ry = math.max(0.5, (y1 - y0).abs() * 0.5);
  final safeTurns = turns.clamp(0.5, 12.0);
  final startR = innerRatio.clamp(0.0, 0.5);
  final totalSteps = (safeTurns * stepsPerTurn).round().clamp(16, 480);
  return List<Point2D>.generate(totalSteps + 1, (i) {
    final t = i / totalSteps;
    final theta = t * safeTurns * 2.0 * math.pi;
    final frac = startR + (1.0 - startR) * t;
    return Point2D(
      x: cx + rx * frac * math.cos(theta),
      y: cy + ry * frac * math.sin(theta),
    );
  }, growable: false);
}

/// Wrapper around a Rust [StudioObject] storing studio-only UI state
/// (`excluded` for soft-delete/restore, `locked` to prevent edits, optional
/// `groupId` for Vector mode grouping, optional [bezierPath] metadata, and
/// independent Vector-mode appearance properties).
class StudioItem {
  const StudioItem({
    required this.baseObject,
    this.excluded = false,
    this.locked = false,
    this.groupId,
    this.layerId,
    this.bezierPath,
    this.textMeta,
    this.rectMeta,
    this.threadBrand = ThreadBrand.brother,
    this.threadCode,
    this.threadName,
    this.fabricPresetId,
    this.hasFill = true,
    this.strokeColorIndex,
    this.strokeWidthMm = 0.0,
    this.strokeCap = VectorStrokeCap.round,
    this.strokeJoin = VectorStrokeJoin.round,
    this.strokeAlign = VectorStrokeAlign.center,
    this.strokeDashPattern = const <double>[],
    this.opacity = 1.0,
    this.blendMode = VectorBlendMode.normal,
    this.fillGradient,
    this.appearanceStack = const <AppearanceStackEntry>[],
    this.linkedSwatchId,
  });

  final StudioObject baseObject;
  final bool excluded;
  final bool locked;
  final String? groupId;
  final String? layerId;
  final StudioBezierPath? bezierPath;
  final StudioTextMeta? textMeta;
  final StudioRectMeta? rectMeta;
  final ThreadBrand threadBrand;
  final String? threadCode;
  final String? threadName;
  final FabricPresetId? fabricPresetId;
  final bool hasFill;
  final int? strokeColorIndex;
  final double strokeWidthMm;
  final VectorStrokeCap strokeCap;
  final VectorStrokeJoin strokeJoin;
  final VectorStrokeAlign strokeAlign;
  final List<double> strokeDashPattern;
  final double opacity;
  final VectorBlendMode blendMode;
  final VectorGradient? fillGradient;
  final List<AppearanceStackEntry> appearanceStack;
  final String? linkedSwatchId;

  String get id => baseObject.id;
  bool get visible => baseObject.visible;
  StitchType get stitchType => baseObject.stitchType;
  int get brotherIndex => baseObject.brotherIndex;
  String get brotherName => baseObject.brotherName;
  String get effectiveThreadCode => threadCode ?? '$brotherIndex';
  String get effectiveThreadName => threadName ?? brotherName;
  ThreadSwatch get threadSwatch => ThreadSwatch(
        brand: threadBrand,
        code: effectiveThreadCode,
        name: effectiveThreadName,
        r: colorR,
        g: colorG,
        b: colorB,
      );
  int get colorR => baseObject.colorR;
  int get colorG => baseObject.colorG;
  int get colorB => baseObject.colorB;
  int get argb =>
      0xFF000000 | ((colorR & 0xFF) << 16) | ((colorG & 0xFF) << 8) | (colorB & 0xFF);
  bool get hasStroke => strokeColorIndex != null && strokeWidthMm > 0.0;
  BrotherThreadColor? get strokeColor => strokeColorIndex == null
      ? null
      : BrotherPalette.byIndex(strokeColorIndex!);
  int? get strokeArgb => strokeColor?.argb;

  StudioItem copyWith({
    StudioObject? baseObject,
    bool? excluded,
    bool? locked,
    Object? groupId = _unset,
    Object? layerId = _unset,
    Object? bezierPath = _unset,
    Object? textMeta = _unset,
    Object? rectMeta = _unset,
    ThreadBrand? threadBrand,
    Object? threadCode = _unset,
    Object? threadName = _unset,
    Object? fabricPresetId = _unset,
    bool? hasFill,
    Object? strokeColorIndex = _unset,
    double? strokeWidthMm,
    VectorStrokeCap? strokeCap,
    VectorStrokeJoin? strokeJoin,
    VectorStrokeAlign? strokeAlign,
    List<double>? strokeDashPattern,
    double? opacity,
    VectorBlendMode? blendMode,
    Object? fillGradient = _unset,
    List<AppearanceStackEntry>? appearanceStack,
    Object? linkedSwatchId = _unset,
  }) {
    return StudioItem(
      baseObject: baseObject ?? this.baseObject,
      excluded: excluded ?? this.excluded,
      locked: locked ?? this.locked,
      groupId: identical(groupId, _unset) ? this.groupId : groupId as String?,
      layerId: identical(layerId, _unset) ? this.layerId : layerId as String?,
      bezierPath: identical(bezierPath, _unset)
          ? this.bezierPath
          : bezierPath as StudioBezierPath?,
      textMeta: identical(textMeta, _unset)
          ? this.textMeta
          : textMeta as StudioTextMeta?,
      rectMeta: identical(rectMeta, _unset)
          ? this.rectMeta
          : rectMeta as StudioRectMeta?,
      threadBrand: threadBrand ?? this.threadBrand,
      threadCode: identical(threadCode, _unset)
          ? this.threadCode
          : threadCode as String?,
      threadName: identical(threadName, _unset)
          ? this.threadName
          : threadName as String?,
      fabricPresetId: identical(fabricPresetId, _unset)
          ? this.fabricPresetId
          : fabricPresetId as FabricPresetId?,
      hasFill: hasFill ?? this.hasFill,
      strokeColorIndex: identical(strokeColorIndex, _unset)
          ? this.strokeColorIndex
          : strokeColorIndex as int?,
      strokeWidthMm: strokeWidthMm ?? this.strokeWidthMm,
      strokeCap: strokeCap ?? this.strokeCap,
      strokeJoin: strokeJoin ?? this.strokeJoin,
      strokeAlign: strokeAlign ?? this.strokeAlign,
      strokeDashPattern: strokeDashPattern ?? this.strokeDashPattern,
      opacity: opacity ?? this.opacity,
      blendMode: blendMode ?? this.blendMode,
      fillGradient: identical(fillGradient, _unset)
          ? this.fillGradient
          : fillGradient as VectorGradient?,
      appearanceStack: appearanceStack ?? this.appearanceStack,
      linkedSwatchId: identical(linkedSwatchId, _unset)
          ? this.linkedSwatchId
          : linkedSwatchId as String?,
    );
  }
}

/// Default stitch parameters mirroring Rust `StitchParams::default()`.
StitchParams defaultStitchParams() => const StitchParams(
      angleDeg: 45.0,
      rowSpacingMm: 0.40,
      maxStitchLengthMm: 3.0,
      staggers: 4,
      pullCompMm: 0.20,
      pullCompPercent: 0.0,
      expandMm: 0.0,
      underpath: true,
      gapFillRows: 0,
      edgeRunUnderlay: true,
      tatamiUnderlay: false,
      tatamiUnderlayInsetMm: 0.6,
      tatamiUnderlaySpacingMm: 1.2,
      tatamiUnderlayAngleOffsetDeg: 90.0,
      runningStitchLengthMm: 2.5,
      runningStitchToleranceMm: 0.15,
      satinMethod: SatinMethod.satin,
      satinWidthMm: 1.6,
      satinSpacingMm: 0.40,
      satinPushCompMm: 0.0,
      satinPullCompMm: 0.15,
      satinPullCompPercent: 0.0,
      satinMaxStitchLengthMm: 7.0,
      satinSplitMethod: SatinSplitMethod.default_,
      satinShortStitchDistanceMm: 0.25,
      satinShortStitchInsetPercent: 15.0,
      satinCenterWalkUnderlay: true,
      satinContourUnderlay: false,
      satinZigzagUnderlay: false,
      satinContourInsetMm: 0.4,
      satinZigzagSpacingMm: 1.8,
      lockStitches: true,
      beanRepeats: 1,
    );

/// Default `vtracer` 1.0 configuration mirroring Rust `TraceConfig::default()`.
TraceConfig defaultTraceConfig({double targetWidthMm = 90.0}) => TraceConfig(
      clustering: TraceClusteringMode.colorCluster,
      targetWidthMm: targetWidthMm,
      maxColors: null,
      colorPrecision: 6,
      layerDifference: 16,
      filterSpeckle: 2,
      cornerThreshold: 60,
      spliceThreshold: 45,
      lengthThreshold: 4.0,
      watershedDetail: 128,
      removeBackground: true,
      snapDarkOutlines: true,
      flattenToleranceMm: 0.04,
    );

/// Converts a pure-Dart [MachinePreset] into the Rust [MachineConfig] DTO.
MachineConfig machineConfigFromPreset(MachinePreset preset) => MachineConfig(
      hoopWidthMm: preset.hoopWidthMm,
      hoopHeightMm: preset.hoopHeightMm,
      maxStitchLengthMm: preset.maxStitchLengthMm,
    );

const Object _unset = Object();

/// Creates a modified copy of an FRB-generated [TraceConfig].
TraceConfig copyTraceConfig(
  TraceConfig base, {
  TraceClusteringMode? clustering,
  double? targetWidthMm,
  Object? maxColors = _unset,
  int? colorPrecision,
  int? layerDifference,
  int? filterSpeckle,
  int? cornerThreshold,
  int? spliceThreshold,
  double? lengthThreshold,
  int? watershedDetail,
  bool? removeBackground,
  bool? snapDarkOutlines,
  double? flattenToleranceMm,
}) {
  return TraceConfig(
    clustering: clustering ?? base.clustering,
    targetWidthMm: targetWidthMm ?? base.targetWidthMm,
    maxColors: identical(maxColors, _unset) ? base.maxColors : maxColors as int?,
    colorPrecision: colorPrecision ?? base.colorPrecision,
    layerDifference: layerDifference ?? base.layerDifference,
    filterSpeckle: filterSpeckle ?? base.filterSpeckle,
    cornerThreshold: cornerThreshold ?? base.cornerThreshold,
    spliceThreshold: spliceThreshold ?? base.spliceThreshold,
    lengthThreshold: lengthThreshold ?? base.lengthThreshold,
    watershedDetail: watershedDetail ?? base.watershedDetail,
    removeBackground: removeBackground ?? base.removeBackground,
    snapDarkOutlines: snapDarkOutlines ?? base.snapDarkOutlines,
    flattenToleranceMm: flattenToleranceMm ?? base.flattenToleranceMm,
  );
}

/// Creates a modified copy of an FRB-generated [StitchParams].
StitchParams copyStitchParams(
  StitchParams base, {
  double? angleDeg,
  double? rowSpacingMm,
  double? maxStitchLengthMm,
  int? staggers,
  double? pullCompMm,
  double? pullCompPercent,
  double? expandMm,
  bool? underpath,
  int? gapFillRows,
  bool? edgeRunUnderlay,
  bool? tatamiUnderlay,
  double? tatamiUnderlayInsetMm,
  double? tatamiUnderlaySpacingMm,
  double? tatamiUnderlayAngleOffsetDeg,
  double? runningStitchLengthMm,
  double? runningStitchToleranceMm,
  SatinMethod? satinMethod,
  double? satinWidthMm,
  double? satinSpacingMm,
  double? satinPushCompMm,
  double? satinPullCompMm,
  double? satinPullCompPercent,
  double? satinMaxStitchLengthMm,
  SatinSplitMethod? satinSplitMethod,
  double? satinShortStitchDistanceMm,
  double? satinShortStitchInsetPercent,
  bool? satinCenterWalkUnderlay,
  bool? satinContourUnderlay,
  bool? satinZigzagUnderlay,
  double? satinContourInsetMm,
  double? satinZigzagSpacingMm,
  bool? lockStitches,
  int? beanRepeats,
}) {
  return StitchParams(
    angleDeg: angleDeg ?? base.angleDeg,
    rowSpacingMm: rowSpacingMm ?? base.rowSpacingMm,
    maxStitchLengthMm: maxStitchLengthMm ?? base.maxStitchLengthMm,
    staggers: staggers ?? base.staggers,
    pullCompMm: pullCompMm ?? base.pullCompMm,
    pullCompPercent: pullCompPercent ?? base.pullCompPercent,
    expandMm: expandMm ?? base.expandMm,
    underpath: underpath ?? base.underpath,
    gapFillRows: gapFillRows ?? base.gapFillRows,
    edgeRunUnderlay: edgeRunUnderlay ?? base.edgeRunUnderlay,
    tatamiUnderlay: tatamiUnderlay ?? base.tatamiUnderlay,
    tatamiUnderlayInsetMm: tatamiUnderlayInsetMm ?? base.tatamiUnderlayInsetMm,
    tatamiUnderlaySpacingMm:
        tatamiUnderlaySpacingMm ?? base.tatamiUnderlaySpacingMm,
    tatamiUnderlayAngleOffsetDeg:
        tatamiUnderlayAngleOffsetDeg ?? base.tatamiUnderlayAngleOffsetDeg,
    runningStitchLengthMm:
        runningStitchLengthMm ?? base.runningStitchLengthMm,
    runningStitchToleranceMm:
        runningStitchToleranceMm ?? base.runningStitchToleranceMm,
    satinMethod: satinMethod ?? base.satinMethod,
    satinWidthMm: satinWidthMm ?? base.satinWidthMm,
    satinSpacingMm: satinSpacingMm ?? base.satinSpacingMm,
    satinPushCompMm: satinPushCompMm ?? base.satinPushCompMm,
    satinPullCompMm: satinPullCompMm ?? base.satinPullCompMm,
    satinPullCompPercent: satinPullCompPercent ?? base.satinPullCompPercent,
    satinMaxStitchLengthMm:
        satinMaxStitchLengthMm ?? base.satinMaxStitchLengthMm,
    satinSplitMethod: satinSplitMethod ?? base.satinSplitMethod,
    satinShortStitchDistanceMm:
        satinShortStitchDistanceMm ?? base.satinShortStitchDistanceMm,
    satinShortStitchInsetPercent:
        satinShortStitchInsetPercent ?? base.satinShortStitchInsetPercent,
    satinCenterWalkUnderlay:
        satinCenterWalkUnderlay ?? base.satinCenterWalkUnderlay,
    satinContourUnderlay: satinContourUnderlay ?? base.satinContourUnderlay,
    satinZigzagUnderlay: satinZigzagUnderlay ?? base.satinZigzagUnderlay,
    satinContourInsetMm: satinContourInsetMm ?? base.satinContourInsetMm,
    satinZigzagSpacingMm: satinZigzagSpacingMm ?? base.satinZigzagSpacingMm,
    lockStitches: lockStitches ?? base.lockStitches,
    beanRepeats: beanRepeats ?? base.beanRepeats,
  );
}

/// Creates a modified copy of an FRB-generated [StudioObject].
StudioObject copyStudioObject(
  StudioObject base, {
  String? id,
  int? brotherIndex,
  String? brotherName,
  int? colorR,
  int? colorG,
  int? colorB,
  bool? visible,
  bool? isDarkOutline,
  StitchType? stitchType,
  List<Polygon2D>? polygons,
  Object? satinRails = _unset,
  StitchParams? params,
  bool? hasFill,
  Object? strokeColorIndex = _unset,
  double? strokeWidthMm,
}) {
  return StudioObject(
    id: id ?? base.id,
    brotherIndex: brotherIndex ?? base.brotherIndex,
    brotherName: brotherName ?? base.brotherName,
    colorR: colorR ?? base.colorR,
    colorG: colorG ?? base.colorG,
    colorB: colorB ?? base.colorB,
    visible: visible ?? base.visible,
    isDarkOutline: isDarkOutline ?? base.isDarkOutline,
    stitchType: stitchType ?? base.stitchType,
    polygons: polygons ?? base.polygons,
    satinRails: identical(satinRails, _unset)
        ? base.satinRails
        : satinRails as SatinRails?,
    params: params ?? base.params,
    hasFill: hasFill ?? base.hasFill,
    strokeColorIndex: identical(strokeColorIndex, _unset)
        ? base.strokeColorIndex
        : strokeColorIndex as int?,
    strokeWidthMm: strokeWidthMm ?? base.strokeWidthMm,
  );
}

/// Mirrors Rust `routing::autoroute::objects_from_document` so every traced
/// or imported shape becomes an independently editable [StudioObject].
List<StudioObject> studioObjectsFromVectorDocument(
  VectorDocument doc,
  StitchParams defaults,
) {
  const angleCycle = <double>[45.0, 135.0, 0.0, 90.0];
  return List<StudioObject>.generate(doc.shapes.length, (i) {
    final shape = doc.shapes[i];
    final angle = (defaults.angleDeg - 45.0).abs() < 1e-4
        ? angleCycle[i % angleCycle.length]
        : defaults.angleDeg;
    final params = copyStitchParams(defaults, angleDeg: angle);
    final stitchType = shape.strokeWidthMm != null
        ? StitchType.runningStitch
        : StitchType.tatamiFill;

    return StudioObject(
      id: shape.id,
      brotherIndex: shape.brotherIndex,
      brotherName: shape.brotherName,
      colorR: shape.brotherR,
      colorG: shape.brotherG,
      colorB: shape.brotherB,
      visible: true,
      isDarkOutline: shape.isDarkOutline,
      stitchType: stitchType,
      polygons: shape.polygons,
      params: params,
      hasFill: shape.strokeWidthMm == null,
      strokeColorIndex: shape.strokeWidthMm == null ? null : shape.brotherIndex,
      strokeWidthMm: shape.strokeWidthMm ?? 0.0,
    );
  });
}

/// Axis-aligned bounds across all polygons and satin rails in [objects].
Bounds2D computeObjectsBounds(List<StudioObject> objects) {
  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;

  void includePoint(Point2D p) {
    if (p.x < minX) minX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.x > maxX) maxX = p.x;
    if (p.y > maxY) maxY = p.y;
  }

  for (final obj in objects) {
    for (final poly in obj.polygons) {
      for (final p in poly.outer) {
        includePoint(p);
      }
      for (final hole in poly.holes) {
        for (final p in hole.points) {
          includePoint(p);
        }
      }
    }
    final sr = obj.satinRails;
    if (sr != null) {
      for (final p in sr.railA) {
        includePoint(p);
      }
      for (final p in sr.railB) {
        includePoint(p);
      }
      for (final rung in sr.rungs) {
        for (final p in rung.points) {
          includePoint(p);
        }
      }
    }
  }

  if (!minX.isFinite) {
    return const Bounds2D(minX: 0, minY: 0, maxX: 0, maxY: 0);
  }
  return Bounds2D(minX: minX, minY: minY, maxX: maxX, maxY: maxY);
}

/// Scales [obj] around `(centerX, centerY)` and then rotates it clockwise by
/// [rotationDeg] degrees.
StudioObject transformStudioObject(
  StudioObject obj, {
  required double centerX,
  required double centerY,
  required double scaleX,
  required double scaleY,
  required double rotationDeg,
}) {
  final rad = rotationDeg * math.pi / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);
  final areaScale = (scaleX * scaleY).abs();

  final isIdentity = (scaleX - 1.0).abs() < 1e-6 &&
      (scaleY - 1.0).abs() < 1e-6 &&
      rotationDeg.abs() < 1e-6;
  if (isIdentity) return obj;

  Point2D xform(Point2D p) {
    final sx = (p.x - centerX) * scaleX;
    final sy = (p.y - centerY) * scaleY;
    final rx = sx * cosA - sy * sinA;
    final ry = sx * sinA + sy * cosA;
    return Point2D(x: centerX + rx, y: centerY + ry);
  }

  final polygons = obj.polygons
      .map(
        (poly) => Polygon2D(
          outer: poly.outer.map(xform).toList(growable: false),
          holes: poly.holes
              .map((h) => Ring2D(points: h.points.map(xform).toList(growable: false)))
              .toList(growable: false),
          areaMm2: poly.areaMm2 < 0 ? poly.areaMm2 : poly.areaMm2 * areaScale,
        ),
      )
      .toList(growable: false);

  final sr = obj.satinRails;
  final transformedRails = sr == null
      ? null
      : SatinRails(
          railA: sr.railA.map(xform).toList(growable: false),
          railB: sr.railB.map(xform).toList(growable: false),
          rungs: sr.rungs
              .map((r) => Ring2D(points: r.points.map(xform).toList(growable: false)))
              .toList(growable: false),
          reverseMode: sr.reverseMode,
        );

  return copyStudioObject(
    obj,
    polygons: polygons,
    satinRails: transformedRails,
  );
}

/// Returns `true` when [poly] represents an explicitly open polyline
/// (`areaMm2 < 0` sentinel) or has fewer than 3 vertices.
bool isOpenPolygon(Polygon2D poly) =>
    poly.areaMm2 < 0 || poly.outer.length < 3;

/// Computes the absolute shoelace area (mm²) of a closed polygon ring.
double computeRingAreaMm2(List<Point2D> ring) {
  if (ring.length < 3) return 0.0;
  var sum = 0.0;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    sum += ring[j].x * ring[i].y - ring[i].x * ring[j].y;
  }
  return sum.abs() * 0.5;
}

/// Inverse of [transformStudioObject]'s point mapping: undoes clockwise
/// rotation by [rotationDeg] and divides by `(scaleX, scaleY)` around
/// `(centerX, centerY)`.
Point2D inverseTransformPoint(
  Point2D p, {
  required double centerX,
  required double centerY,
  required double scaleX,
  required double scaleY,
  required double rotationDeg,
}) {
  final rad = -rotationDeg * math.pi / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);
  final dx = p.x - centerX;
  final dy = p.y - centerY;
  final rx = dx * cosA - dy * sinA;
  final ry = dx * sinA + dy * cosA;
  final safeSx = scaleX.abs() < 1e-6 ? 1.0 : scaleX;
  final safeSy = scaleY.abs() < 1e-6 ? 1.0 : scaleY;
  return Point2D(
    x: centerX + rx / safeSx,
    y: centerY + ry / safeSy,
  );
}

/// Which ring, rail, or Bézier control point a draggable node-edit handle
/// belongs to.
enum NodeHandleTarget {
  outer,
  hole,
  railA,
  railB,
  bezierAnchor,
  bezierInHandle,
  bezierOutHandle,
}

/// Stable identifier for a draggable vertex shown in Node Edit mode (`N`).
class NodeHandleRef {
  const NodeHandleRef({
    required this.objectId,
    required this.target,
    this.polygonIndex = 0,
    this.holeIndex = 0,
    required this.pointIndex,
  });

  final String objectId;
  final NodeHandleTarget target;
  final int polygonIndex;
  final int holeIndex;
  final int pointIndex;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is NodeHandleRef &&
          other.objectId == objectId &&
          other.target == target &&
          other.polygonIndex == polygonIndex &&
          other.holeIndex == holeIndex &&
          other.pointIndex == pointIndex);

  @override
  int get hashCode =>
      Object.hash(objectId, target, polygonIndex, holeIndex, pointIndex);
}

/// Shared stride used for both painting and hit-testing node-edit vertices.
int nodeDisplayStep(int pointCount) => math.max(1, pointCount ~/ 64);

/// Target edge segment and exact projected insertion coordinate for adding a
/// new vertex in Node Edit mode (`N`).
class SegmentInsertTarget {
  const SegmentInsertTarget({
    required this.objectId,
    required this.target,
    this.polygonIndex = 0,
    this.holeIndex = 0,
    required this.insertIndex,
    required this.projectedDesignMm,
  });

  final String objectId;
  final NodeHandleTarget target;
  final int polygonIndex;
  final int holeIndex;
  final int insertIndex;
  final Point2D projectedDesignMm;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SegmentInsertTarget &&
          other.objectId == objectId &&
          other.target == target &&
          other.polygonIndex == polygonIndex &&
          other.holeIndex == holeIndex &&
          other.insertIndex == insertIndex &&
          (other.projectedDesignMm.x * 1000).round() ==
              (projectedDesignMm.x * 1000).round() &&
          (other.projectedDesignMm.y * 1000).round() ==
              (projectedDesignMm.y * 1000).round());

  @override
  int get hashCode => Object.hash(
        objectId,
        target,
        polygonIndex,
        holeIndex,
        insertIndex,
        (projectedDesignMm.x * 1000).round(),
        (projectedDesignMm.y * 1000).round(),
      );
}

/// Projects `(px, py)` onto segment `(ax, ay) -> (bx, by)` returning the
/// closest point, normalized parameter `t` in `[0, 1]`, and squared distance.
({double x, double y, double t, double distSq}) projectPointOntoSegment(
  double px,
  double py,
  double ax,
  double ay,
  double bx,
  double by,
) {
  final dx = bx - ax;
  final dy = by - ay;
  final lenSq = dx * dx + dy * dy;
  if (lenSq <= 1e-12) {
    final ex = px - ax;
    final ey = py - ay;
    return (x: ax, y: ay, t: 0.0, distSq: ex * ex + ey * ey);
  }
  final t = (((px - ax) * dx + (py - ay) * dy) / lenSq).clamp(0.0, 1.0);
  final cx = ax + dx * t;
  final cy = ay + dy * t;
  final ex = px - cx;
  final ey = py - cy;
  return (x: cx, y: cy, t: t, distSq: ex * ex + ey * ey);
}

/// Hit-tests all edge segments of unlocked selected visible objects for node
/// insertion, ignoring clicks within [endpointExclusionMm] of an existing node.
SegmentInsertTarget? hitTestSelectedSegment(
  List<StudioObject> visibleObjects,
  Set<String> selectedIds,
  double xMm,
  double yMm, {
  required double toleranceMm,
  double endpointExclusionMm = 0.0,
  Set<String> lockedIds = const {},
}) {
  if (selectedIds.isEmpty || toleranceMm <= 0) return null;
  final tolSq = toleranceMm * toleranceMm;
  final exclSq = endpointExclusionMm * endpointExclusionMm;

  SegmentInsertTarget? best;
  var bestDistSq = tolSq;

  void testRing(
    List<Point2D> ring,
    String objId,
    NodeHandleTarget target,
    int polyIdx,
    int holeIdx, {
    required bool closed,
  }) {
    if (ring.length < 2) return;
    final segCount = closed ? ring.length : ring.length - 1;
    for (var i = 0; i < segCount; i++) {
      final a = ring[i];
      final b = ring[(i + 1) % ring.length];
      final proj = projectPointOntoSegment(xMm, yMm, a.x, a.y, b.x, b.y);
      if (proj.distSq > bestDistSq) continue;

      if (exclSq > 0) {
        final dASq = (proj.x - a.x) * (proj.x - a.x) +
            (proj.y - a.y) * (proj.y - a.y);
        final dBSq = (proj.x - b.x) * (proj.x - b.x) +
            (proj.y - b.y) * (proj.y - b.y);
        if (dASq <= exclSq || dBSq <= exclSq) continue;
      }

      bestDistSq = proj.distSq;
      best = SegmentInsertTarget(
        objectId: objId,
        target: target,
        polygonIndex: polyIdx,
        holeIndex: holeIdx,
        insertIndex: i + 1,
        projectedDesignMm: Point2D(x: proj.x, y: proj.y),
      );
    }
  }

  for (final obj in visibleObjects) {
    if (!selectedIds.contains(obj.id) || lockedIds.contains(obj.id)) continue;
    final sr = obj.satinRails;
    if (sr != null) {
      testRing(sr.railA, obj.id, NodeHandleTarget.railA, 0, 0, closed: false);
      testRing(sr.railB, obj.id, NodeHandleTarget.railB, 0, 0, closed: false);
    }
    for (var pi = 0; pi < obj.polygons.length; pi++) {
      final poly = obj.polygons[pi];
      testRing(
        poly.outer,
        obj.id,
        NodeHandleTarget.outer,
        pi,
        0,
        closed: !isOpenPolygon(poly),
      );
      for (var hi = 0; hi < poly.holes.length; hi++) {
        testRing(
          poly.holes[hi].points,
          obj.id,
          NodeHandleTarget.hole,
          pi,
          hi,
          closed: true,
        );
      }
    }
  }
  return best;
}

/// Translates all polygon vertices and satin rails of [obj] by `(dx, dy)`.
StudioObject translateStudioObject(StudioObject obj, double dx, double dy) {
  if (dx.abs() < 1e-9 && dy.abs() < 1e-9) return obj;

  Point2D shift(Point2D p) => Point2D(x: p.x + dx, y: p.y + dy);

  final polygons = obj.polygons
      .map(
        (poly) => Polygon2D(
          outer: poly.outer.map(shift).toList(growable: false),
          holes: poly.holes
              .map(
                (h) => Ring2D(points: h.points.map(shift).toList(growable: false)),
              )
              .toList(growable: false),
          areaMm2: poly.areaMm2,
        ),
      )
      .toList(growable: false);

  final sr = obj.satinRails;
  final nextRails = sr == null
      ? null
      : SatinRails(
          railA: sr.railA.map(shift).toList(growable: false),
          railB: sr.railB.map(shift).toList(growable: false),
          rungs: sr.rungs
              .map(
                (r) => Ring2D(points: r.points.map(shift).toList(growable: false)),
              )
              .toList(growable: false),
          reverseMode: sr.reverseMode,
        );

  return copyStudioObject(obj, polygons: polygons, satinRails: nextRails);
}

/// Mirrors all polygon vertices and satin rails of [obj] across `x = pivotX`
/// (when [horizontal] is true) or `y = pivotY`.
StudioObject flipStudioObject(
  StudioObject obj, {
  required double pivotX,
  required double pivotY,
  required bool horizontal,
}) {
  Point2D mirror(Point2D p) => horizontal
      ? Point2D(x: 2.0 * pivotX - p.x, y: p.y)
      : Point2D(x: p.x, y: 2.0 * pivotY - p.y);

  final polygons = obj.polygons
      .map(
        (poly) => Polygon2D(
          outer: poly.outer.map(mirror).toList(growable: false),
          holes: poly.holes
              .map(
                (h) => Ring2D(points: h.points.map(mirror).toList(growable: false)),
              )
              .toList(growable: false),
          areaMm2: poly.areaMm2,
        ),
      )
      .toList(growable: false);

  final sr = obj.satinRails;
  final nextRails = sr == null
      ? null
      : SatinRails(
          railA: sr.railA.map(mirror).toList(growable: false),
          railB: sr.railB.map(mirror).toList(growable: false),
          rungs: sr.rungs
              .map(
                (r) => Ring2D(points: r.points.map(mirror).toList(growable: false)),
              )
              .toList(growable: false),
          reverseMode: sr.reverseMode,
        );

  return copyStudioObject(obj, polygons: polygons, satinRails: nextRails);
}

StudioObject _mapStudioObjectPoints(
  StudioObject obj,
  Point2D Function(Point2D) map,
) {
  final polygons = obj.polygons
      .map((poly) {
        final nextOuter = poly.outer.map(map).toList(growable: false);
        final nextHoles = poly.holes
            .map((h) => Ring2D(points: h.points.map(map).toList(growable: false)))
            .toList(growable: false);
        double area = poly.areaMm2;
        if (area >= 0) {
          final holeA = nextHoles.fold<double>(
            0.0,
            (sum, h) => sum + computeRingAreaMm2(h.points),
          );
          area = math.max(0.0, computeRingAreaMm2(nextOuter) - holeA);
        }
        return Polygon2D(outer: nextOuter, holes: nextHoles, areaMm2: area);
      })
      .toList(growable: false);

  final sr = obj.satinRails;
  final nextRails = sr == null
      ? null
      : SatinRails(
          railA: sr.railA.map(map).toList(growable: false),
          railB: sr.railB.map(map).toList(growable: false),
          rungs: sr.rungs
              .map((r) => Ring2D(points: r.points.map(map).toList(growable: false)))
              .toList(growable: false),
          reverseMode: sr.reverseMode,
        );

  return copyStudioObject(obj, polygons: polygons, satinRails: nextRails);
}

/// Scales all polygon vertices and satin rails of [obj] around
/// `(pivotX, pivotY)`.
StudioObject scaleStudioObject(
  StudioObject obj, {
  required double pivotX,
  required double pivotY,
  required double scaleX,
  required double scaleY,
}) {
  return _mapStudioObjectPoints(
    obj,
    (p) => Point2D(
      x: pivotX + (p.x - pivotX) * scaleX,
      y: pivotY + (p.y - pivotY) * scaleY,
    ),
  );
}

/// Rotates all polygon vertices and satin rails of [obj] clockwise by
/// [angleDeg] around `(pivotX, pivotY)`.
StudioObject rotateStudioObject(
  StudioObject obj, {
  required double pivotX,
  required double pivotY,
  required double angleDeg,
}) {
  if (angleDeg.abs() < 1e-6) return obj;
  final rad = angleDeg * math.pi / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);
  return _mapStudioObjectPoints(obj, (p) {
    final dx = p.x - pivotX;
    final dy = p.y - pivotY;
    return Point2D(
      x: pivotX + dx * cosA - dy * sinA,
      y: pivotY + dx * sinA + dy * cosA,
    );
  });
}

/// Shears (skews) all polygon vertices and satin rails of [obj] around
/// `(pivotX, pivotY)`, clamping angles to `[-60°, 60°]`.
StudioObject shearStudioObject(
  StudioObject obj, {
  required double pivotX,
  required double pivotY,
  double shearXDeg = 0.0,
  double shearYDeg = 0.0,
}) {
  final kx = math.tan(shearXDeg.clamp(-60.0, 60.0) * math.pi / 180.0);
  final ky = math.tan(shearYDeg.clamp(-60.0, 60.0) * math.pi / 180.0);
  if (kx.abs() < 1e-6 && ky.abs() < 1e-6) return obj;
  return _mapStudioObjectPoints(obj, (p) {
    final dx = p.x - pivotX;
    final dy = p.y - pivotY;
    return Point2D(
      x: pivotX + dx + kx * dy,
      y: pivotY + dy + ky * dx,
    );
  });
}

/// Total editable vertex count across all outer rings, holes, and satin rails.
int objectVertexCount(StudioObject obj) {
  var count = 0;
  for (final poly in obj.polygons) {
    count += poly.outer.length;
    for (final hole in poly.holes) {
      count += hole.points.length;
    }
  }
  final sr = obj.satinRails;
  if (sr != null) {
    count += sr.railA.length + sr.railB.length;
  }
  return count;
}

/// Precomputed slice of one color block in the Slow Redraw Simulator timeline.
class SimulatorBlockSlice {
  const SimulatorBlockSlice({
    required this.blockIndex,
    required this.startStitch,
    required this.endStitch,
    required this.brotherIndex,
    required this.brotherName,
    required this.argb,
    required this.coordsMm,
    required this.commands,
    required this.cmdIndexForStitch,
  });

  final int blockIndex;
  final int startStitch;
  final int endStitch; // exclusive
  final int brotherIndex;
  final String brotherName;
  final int argb;
  final Float32List coordsMm;
  final Uint8List commands;
  final List<int> cmdIndexForStitch;
}

/// Cursor snapshot describing the active stitch index, thread color, and
/// physical needle position in design millimeters.
class SimulatorCursorInfo {
  const SimulatorCursorInfo({
    required this.stitchIndex,
    required this.blockIndex,
    required this.cmdIndex,
    required this.brotherIndex,
    required this.brotherName,
    required this.argb,
    required this.needleX,
    required this.needleY,
  });

  final int stitchIndex;
  final int blockIndex;
  final int cmdIndex;
  final int brotherIndex;
  final String brotherName;
  final int argb;
  final double needleX;
  final double needleY;
}

/// Precomputed immutable index over a [StitchPlan] for O(log B) scrubbing and
/// 60 fps Slow Redraw playback.
class SimulatorTimeline {
  const SimulatorTimeline({
    required this.totalStitches,
    required this.blocks,
  });

  static const SimulatorTimeline empty = SimulatorTimeline(
    totalStitches: 0,
    blocks: [],
  );

  final int totalStitches;
  final List<SimulatorBlockSlice> blocks;

  factory SimulatorTimeline.fromPlan(StitchPlan? plan) {
    if (plan == null || plan.blocks.isEmpty) return empty;
    final slices = <SimulatorBlockSlice>[];
    var cursor = 0;

    for (var bi = 0; bi < plan.blocks.length; bi++) {
      final block = plan.blocks[bi];
      final count = math.min(block.commands.length, block.coordsMm.length ~/ 2);
      final cmdIndices = <int>[];
      for (var ci = 0; ci < count; ci++) {
        final cmd = block.commands[ci];
        if (cmd == 0 || cmd == 3) {
          cmdIndices.add(ci);
        }
      }
      final start = cursor;
      cursor += cmdIndices.length;
      final argb = 0xFF000000 |
          ((block.colorR & 0xFF) << 16) |
          ((block.colorG & 0xFF) << 8) |
          (block.colorB & 0xFF);
      slices.add(
        SimulatorBlockSlice(
          blockIndex: bi,
          startStitch: start,
          endStitch: cursor,
          brotherIndex: block.brotherIndex,
          brotherName: block.brotherName,
          argb: argb,
          coordsMm: block.coordsMm,
          commands: block.commands,
          cmdIndexForStitch: cmdIndices,
        ),
      );
    }

    return SimulatorTimeline(totalStitches: cursor, blocks: slices);
  }

  /// Resolves needle position & active thread block for a 0-based stitch count
  /// in `[0 .. totalStitches]`.
  SimulatorCursorInfo? cursorAt(int stitchIndex) {
    if (blocks.isEmpty || totalStitches == 0) return null;
    final clamped = stitchIndex.clamp(0, totalStitches);

    if (clamped == 0) {
      for (final slice in blocks) {
        if (slice.cmdIndexForStitch.isNotEmpty) {
          final ci = slice.cmdIndexForStitch.first;
          return SimulatorCursorInfo(
            stitchIndex: 0,
            blockIndex: slice.blockIndex,
            cmdIndex: ci,
            brotherIndex: slice.brotherIndex,
            brotherName: slice.brotherName,
            argb: slice.argb,
            needleX: slice.coordsMm[2 * ci],
            needleY: slice.coordsMm[2 * ci + 1],
          );
        }
      }
      return null;
    }

    // Binary search for the block containing stitch (clamped - 1).
    final target = clamped - 1;
    var lo = 0;
    var hi = blocks.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final slice = blocks[mid];
      if (target < slice.startStitch) {
        hi = mid - 1;
      } else if (target >= slice.endStitch) {
        lo = mid + 1;
      } else {
        final localIdx = target - slice.startStitch;
        final ci = slice.cmdIndexForStitch[localIdx];
        return SimulatorCursorInfo(
          stitchIndex: clamped,
          blockIndex: slice.blockIndex,
          cmdIndex: ci,
          brotherIndex: slice.brotherIndex,
          brotherName: slice.brotherName,
          argb: slice.argb,
          needleX: slice.coordsMm[2 * ci],
          needleY: slice.coordsMm[2 * ci + 1],
        );
      }
    }

    final last = blocks.lastWhere((s) => s.cmdIndexForStitch.isNotEmpty);
    final ci = last.cmdIndexForStitch.last;
    return SimulatorCursorInfo(
      stitchIndex: totalStitches,
      blockIndex: last.blockIndex,
      cmdIndex: ci,
      brotherIndex: last.brotherIndex,
      brotherName: last.brotherName,
      argb: last.argb,
      needleX: last.coordsMm[2 * ci],
      needleY: last.coordsMm[2 * ci + 1],
    );
  }
}

bool _ringContainsPoint(List<Point2D> ring, double x, double y) {
  if (ring.length < 3) return false;
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final pi = ring[i];
    final pj = ring[j];
    final intersects = ((pi.y > y) != (pj.y > y)) &&
        (x < (pj.x - pi.x) * (y - pi.y) / (pj.y - pi.y + 1e-12) + pi.x);
    if (intersects) inside = !inside;
  }
  return inside;
}

/// Returns `true` when `(x, y)` lies inside [poly]'s outer ring and outside
/// all interior holes.
bool polygonContainsPoint(Polygon2D poly, double x, double y) {
  if (isOpenPolygon(poly)) return false;
  if (!_ringContainsPoint(poly.outer, x, y)) return false;
  for (final hole in poly.holes) {
    if (_ringContainsPoint(hole.points, x, y)) return false;
  }
  return true;
}

double _distanceToSegment(
  double px,
  double py,
  double ax,
  double ay,
  double bx,
  double by,
) {
  final dx = bx - ax;
  final dy = by - ay;
  final lenSq = dx * dx + dy * dy;
  if (lenSq <= 1e-12) {
    return math.sqrt((px - ax) * (px - ax) + (py - ay) * (py - ay));
  }
  final t = (((px - ax) * dx + (py - ay) * dy) / lenSq).clamp(0.0, 1.0);
  final cx = ax + dx * t;
  final cy = ay + dy * t;
  return math.sqrt((px - cx) * (px - cx) + (py - cy) * (py - cy));
}

double _distanceToRingBoundary(
  List<Point2D> ring,
  double x,
  double y, {
  bool closed = true,
}) {
  if (ring.isEmpty) return double.infinity;
  if (ring.length == 1) {
    return math.sqrt(
      (x - ring.first.x) * (x - ring.first.x) +
          (y - ring.first.y) * (y - ring.first.y),
    );
  }
  var best = double.infinity;
  final segCount = closed ? ring.length : ring.length - 1;
  for (var i = 0; i < segCount; i++) {
    final a = ring[i];
    final b = ring[(i + 1) % ring.length];
    final d = _distanceToSegment(x, y, a.x, a.y, b.x, b.y);
    if (d < best) best = d;
  }
  return best;
}

/// Shortest Euclidean distance from `(x, y)` to any boundary segment of [poly].
double distanceToPolygonBoundary(Polygon2D poly, double x, double y) {
  var best = _distanceToRingBoundary(
    poly.outer,
    x,
    y,
    closed: !isOpenPolygon(poly),
  );
  for (final hole in poly.holes) {
    final d = _distanceToRingBoundary(hole.points, x, y, closed: true);
    if (d < best) best = d;
  }
  return best;
}

double _polygonArea(Polygon2D poly) {
  if (poly.areaMm2 < 0) return 0.0;
  if (poly.areaMm2 > 0) return poly.areaMm2;
  return computeRingAreaMm2(poly.outer);
}

/// Returns total area (mm²) across all polygons belonging to [obj].
double objectTotalAreaMm2(StudioObject obj) {
  var total = 0.0;
  for (final poly in obj.polygons) {
    total += _polygonArea(poly);
  }
  return total;
}

/// Bounds of a single [StudioObject].
Bounds2D objectBounds(StudioObject obj) => computeObjectsBounds([obj]);

/// Hit-tests visible objects at millimeter coordinate `(xMm, yMm)`.
/// When [preferredIds] is non-empty, checks those objects first (filled
/// polygon containment before boundary distance) so dragging an already
/// selected/duplicated shape always grabs it cleanly even when overlapping.
/// Otherwise prefers the top-most / smallest containing polygon and falls back
/// to nearest boundary within [toleranceMm].
String? hitTestObjects(
  List<StudioObject> visibleObjects,
  double xMm,
  double yMm, {
  double toleranceMm = 1.5,
  Set<String> preferredIds = const {},
}) {
  String? hitInList(List<StudioObject> objs) {
    String? bestContainId;
    var bestContainArea = double.infinity;

    for (var i = objs.length - 1; i >= 0; i--) {
      final obj = objs[i];
      for (final poly in obj.polygons) {
        if (polygonContainsPoint(poly, xMm, yMm)) {
          final area = _polygonArea(poly);
          // Strict `<` with reverse iteration keeps the later/top-most polygon
          // when two polygons share equal area (e.g., freshly duplicated shapes).
          if (area < bestContainArea) {
            bestContainArea = area;
            bestContainId = obj.id;
          }
        }
      }
    }
    if (bestContainId != null) return bestContainId;

    String? nearestId;
    var nearestDist = toleranceMm;
    for (var i = objs.length - 1; i >= 0; i--) {
      final obj = objs[i];
      for (final poly in obj.polygons) {
        final d = distanceToPolygonBoundary(poly, xMm, yMm);
        if (d < nearestDist || (nearestId == null && d <= nearestDist)) {
          nearestDist = d;
          nearestId = obj.id;
        }
      }
      final sr = obj.satinRails;
      if (sr != null) {
        final dA = _distanceToRingBoundary(sr.railA, xMm, yMm);
        final dB = _distanceToRingBoundary(sr.railB, xMm, yMm);
        final d = math.min(dA, dB);
        if (d < nearestDist || (nearestId == null && d <= nearestDist)) {
          nearestDist = d;
          nearestId = obj.id;
        }
      }
    }
    return nearestId;
  }

  if (preferredIds.isNotEmpty) {
    final preferred = visibleObjects
        .where((o) => preferredIds.contains(o.id))
        .toList(growable: false);
    if (preferred.isNotEmpty) {
      final preferredHit = hitInList(preferred);
      if (preferredHit != null) return preferredHit;
    }
  }

  return hitInList(visibleObjects);
}

/// Returns IDs of visible objects whose bounding box center or full bounds lie
/// inside `[minX..maxX] × [minY..maxY]` (millimeters).
Set<String> findObjectsInBox(
  List<StudioObject> visibleObjects,
  double minX,
  double minY,
  double maxX,
  double maxY,
) {
  final x0 = math.min(minX, maxX);
  final x1 = math.max(minX, maxX);
  final y0 = math.min(minY, maxY);
  final y1 = math.max(minY, maxY);

  final matched = <String>{};
  for (final obj in visibleObjects) {
    final b = objectBounds(obj);
    final cx = (b.minX + b.maxX) * 0.5;
    final cy = (b.minY + b.maxY) * 0.5;
    final centerInside = cx >= x0 && cx <= x1 && cy >= y0 && cy <= y1;
    final boundsInside =
        b.minX >= x0 && b.maxX <= x1 && b.minY >= y0 && b.maxY <= y1;
    if (centerInside || boundsInside) {
      matched.add(obj.id);
    }
  }
  return matched;
}

/// Returns IDs of visible objects touched by a circular eraser brush centered
/// at `(xMm, yMm)` with radius [radiusMm].
Set<String> findObjectsTouchedByBrush(
  List<StudioObject> visibleObjects,
  double xMm,
  double yMm,
  double radiusMm,
) {
  final r = math.max(0.0, radiusMm);
  final matched = <String>{};
  for (final obj in visibleObjects) {
    var hit = false;
    for (final poly in obj.polygons) {
      if (polygonContainsPoint(poly, xMm, yMm) ||
          distanceToPolygonBoundary(poly, xMm, yMm) <= r) {
        hit = true;
        break;
      }
    }
    if (!hit && obj.satinRails != null) {
      final sr = obj.satinRails!;
      if (_distanceToRingBoundary(sr.railA, xMm, yMm) <= r ||
          _distanceToRingBoundary(sr.railB, xMm, yMm) <= r) {
        hit = true;
      }
    }
    if (hit) matched.add(obj.id);
  }
  return matched;
}

/// Erases sub-segments of an open polyline [pts] that lie within [radiusMm]
/// of any segment along the swept [brushPts] stroke, returning surviving open
/// sub-polylines (`length >= 2`, arc length `>= 0.25 mm`).
List<List<Point2D>> eraseOpenPolylineWithBrush(
  List<Point2D> pts,
  List<Point2D> brushPts,
  double radiusMm,
) {
  if (pts.length < 2 || brushPts.isEmpty || radiusMm <= 0.0) {
    return pts.length >= 2 ? [pts] : const [];
  }

  bool isErased(Point2D p) {
    if (brushPts.length == 1) {
      final b = brushPts.first;
      final dx = p.x - b.x;
      final dy = p.y - b.y;
      return dx * dx + dy * dy <= radiusMm * radiusMm;
    }
    for (var i = 0; i < brushPts.length - 1; i++) {
      final a = brushPts[i];
      final b = brushPts[i + 1];
      if (_distanceToSegment(p.x, p.y, a.x, a.y, b.x, b.y) <= radiusMm) {
        return true;
      }
    }
    return false;
  }

  // Resample open polyline at fine step so partial erasures cut crisply.
  final step = math.max(0.2, math.min(0.5, radiusMm * 0.25));
  final samples = <Point2D>[pts.first];
  for (var i = 0; i < pts.length - 1; i++) {
    final a = pts[i];
    final b = pts[i + 1];
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final segLen = math.sqrt(dx * dx + dy * dy);
    if (segLen < 1e-6) continue;
    final sub = math.max(1, (segLen / step).ceil());
    for (var k = 1; k <= sub; k++) {
      final t = k / sub;
      samples.add(Point2D(x: a.x + dx * t, y: a.y + dy * t));
    }
  }

  final pieces = <List<Point2D>>[];
  var current = <Point2D>[];
  var anyErased = false;
  for (final s in samples) {
    if (isErased(s)) {
      anyErased = true;
      if (current.length >= 2) {
        pieces.add(current);
      }
      current = <Point2D>[];
    } else {
      current.add(s);
    }
  }
  if (current.length >= 2) {
    pieces.add(current);
  }
  if (!anyErased) return [pts];

  return pieces.where((piece) {
    var len = 0.0;
    for (var i = 0; i < piece.length - 1; i++) {
      final dx = piece[i + 1].x - piece[i].x;
      final dy = piece[i + 1].y - piece[i].y;
      len += math.sqrt(dx * dx + dy * dy);
    }
    return len >= 0.25;
  }).toList(growable: false);
}

/// Sanitizes an embroidery design label for the 16-byte PEC `LA:` header.
String sanitizeDesignLabel(String raw) {
  final cleaned = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9_\- ]'), '_');
  final trimmed = cleaned.trim();
  if (trimmed.isEmpty) return 'OPEN_STITCH';
  return trimmed.substring(0, math.min(16, trimmed.length));
}

/// Generates a crisp 200×200 PNG sample emblem that traces cleanly via
/// `vtracer` 1.0 into distinct Brother-palette shapes (Black border,
/// Harvest Gold fill, Vermillion accent, and White highlight dot).
Uint8List createSampleEmblemPng() {
  final image = img.Image(width: 200, height: 200, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(255, 255, 255, 255));

  // Outer black ring.
  img.fillCircle(
    image,
    x: 100,
    y: 100,
    radius: 82,
    color: img.ColorRgba8(0, 0, 0, 255),
  );
  // Harvest Gold shield/disc.
  img.fillCircle(
    image,
    x: 100,
    y: 100,
    radius: 68,
    color: img.ColorRgba8(255, 217, 17, 255),
  );
  // Inner black border accent.
  img.fillCircle(
    image,
    x: 100,
    y: 100,
    radius: 40,
    color: img.ColorRgba8(0, 0, 0, 255),
  );
  // Vermillion red center badge.
  img.fillCircle(
    image,
    x: 100,
    y: 100,
    radius: 30,
    color: img.ColorRgba8(254, 55, 15, 255),
  );
  // Crisp white highlight dot.
  img.fillCircle(
    image,
    x: 88,
    y: 88,
    radius: 9,
    color: img.ColorRgba8(240, 240, 240, 255),
  );

  // Clean vertical/horizontal cross notches for orientation visual cue.
  img.fillRect(
    image,
    x1: 95,
    y1: 28,
    x2: 105,
    y2: 48,
    color: img.ColorRgba8(0, 0, 0, 255),
  );
  img.fillRect(
    image,
    x1: 95,
    y1: 152,
    x2: 105,
    y2: 172,
    color: img.ColorRgba8(0, 0, 0, 255),
  );

  return img.encodePng(image);
}

/// Cross-tab safe internal clipboard storing copied/cut [StudioItem]s already
/// transformed into design-mm space so pasting works identically across tabs.
class StudioClipboard extends ChangeNotifier {
  StudioClipboard._();

  static final StudioClipboard instance = StudioClipboard._();

  List<StudioItem> _items = const [];
  int _pasteCount = 0;

  List<StudioItem> get items => List.unmodifiable(_items);
  int get pasteCount => _pasteCount;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;

  void setItems(List<StudioItem> items) {
    _items = List<StudioItem>.unmodifiable(items);
    _pasteCount = 0;
    notifyListeners();
  }

  void incrementPasteCount() {
    _pasteCount += 1;
  }

  void clear() {
    if (_items.isEmpty && _pasteCount == 0) return;
    _items = const [];
    _pasteCount = 0;
    notifyListeners();
  }
}
