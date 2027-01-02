import 'dart:convert';
import 'dart:math' as math;

import 'design.dart';

/// User-defined named embroidery hoop preset persisted locally.
///
/// Pure Dart (zero `package:flutter`, `dart:ui`, or `dart:io` imports).
class CustomHoopPreset {
  CustomHoopPreset({
    required this.id,
    required String name,
    required double widthMm,
    required double heightMm,
  })  : name = name.trim().isEmpty ? 'Custom Hoop' : name.trim(),
        widthMm = widthMm.clamp(40.0, 360.0),
        heightMm = heightMm.clamp(40.0, 360.0);

  final String id;
  final String name;
  final double widthMm;
  final double heightMm;

  MachinePreset toMachinePreset() => MachinePreset(
        id: id,
        name: name,
        brand: 'Custom',
        hoopWidthMm: widthMm,
        hoopHeightMm: heightMm,
        exportFormat: '.pes',
        exportFormatVersion: '#PES0001',
        paletteName: 'Brother 64',
        maxStitchLengthMm: 12.0,
        maxColors: null,
        isCustom: true,
      );

  CustomHoopPreset copyWith({
    String? id,
    String? name,
    double? widthMm,
    double? heightMm,
  }) =>
      CustomHoopPreset(
        id: id ?? this.id,
        name: name ?? this.name,
        widthMm: widthMm ?? this.widthMm,
        heightMm: heightMm ?? this.heightMm,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'widthMm': widthMm,
        'heightMm': heightMm,
      };

  factory CustomHoopPreset.fromJson(Map<String, dynamic> json) {
    final rawW = json['widthMm'];
    final rawH = json['heightMm'];
    final w = rawW is num && rawW.isFinite ? rawW.toDouble() : 100.0;
    final h = rawH is num && rawH.isFinite ? rawH.toDouble() : 100.0;
    return CustomHoopPreset(
      id: json['id'] is String && (json['id'] as String).trim().isNotEmpty
          ? (json['id'] as String).trim()
          : 'custom_hoop_0',
      name: json['name'] is String ? json['name'] as String : 'Custom Hoop',
      widthMm: w,
      heightMm: h,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CustomHoopPreset &&
          other.id == id &&
          other.name == name &&
          other.widthMm == widthMm &&
          other.heightMm == heightMm);

  @override
  int get hashCode => Object.hash(id, name, widthMm, heightMm);
}

/// Encodes a list of [CustomHoopPreset] entries to JSON for SharedPreferences.
String encodeCustomHoopsJson(List<CustomHoopPreset> hoops) =>
    jsonEncode(hoops.map((h) => h.toJson()).toList(growable: false));

/// Safely decodes a persisted JSON list of [CustomHoopPreset] entries.
List<CustomHoopPreset> decodeCustomHoopsJson(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(CustomHoopPreset.fromJson)
        .toList(growable: false);
  } catch (_) {
    return const [];
  }
}

/// Pure-Dart embroidery machine profile defining hoop dimensions, export format,
/// palette compatibility, and stitch length limits.
class MachinePreset {
  const MachinePreset({
    required this.id,
    required this.name,
    required this.brand,
    required this.hoopWidthMm,
    required this.hoopHeightMm,
    this.exportFormat = '.pes',
    this.exportFormatVersion = '#PES0001',
    this.paletteName = 'Brother 64',
    this.maxStitchLengthMm = 12.0,
    this.maxColors,
    this.isCustom = false,
  });

  final String id;
  final String name;
  final String brand;
  final double hoopWidthMm;
  final double hoopHeightMm;
  final String exportFormat;
  final String exportFormatVersion;
  final String paletteName;
  final double maxStitchLengthMm;
  final int? maxColors;
  final bool isCustom;

  /// Safe default target design width (in mm) keeping comfortable margin inside
  /// the machine hoop (e.g., `90 mm` for Brother SE600 `100 × 100 mm`).
  double get safeDefaultTargetWidthMm {
    final stepped = ((hoopWidthMm * 0.9) / 5.0).floor() * 5.0;
    return stepped.clamp(30.0, math.max(30.0, hoopWidthMm));
  }

  /// Safe default target width (in mm) respecting both hoop width and hoop
  /// height for an image with aspect ratio [aspectHeightOverWidth].
  double safeTargetWidthForAspect(double aspectHeightOverWidth) {
    var width = safeDefaultTargetWidthMm;
    if (aspectHeightOverWidth > 0) {
      final maxHeight = math.max(30.0, hoopHeightMm - 10.0);
      final heightCappedWidth =
          ((maxHeight / aspectHeightOverWidth) / 5.0).floor() * 5.0;
      width = math.min(width, heightCappedWidth);
    }
    return width.clamp(30.0, math.max(30.0, hoopWidthMm));
  }

  /// Returns `true` when a design of [widthMm] × [heightMm] exceeds this
  /// machine's hoop bounds beyond [toleranceMm].
  bool exceedsHoopSize(
    double widthMm,
    double heightMm, {
    double toleranceMm = 0.05,
  }) {
    return widthMm > hoopWidthMm + toleranceMm ||
        heightMm > hoopHeightMm + toleranceMm;
  }

  /// Returns `true` when non-empty [bounds] exceed this machine's hoop bounds.
  bool exceedsHoopBounds(DesignBounds bounds, {double toleranceMm = 0.05}) {
    if (bounds.isEmpty) return false;
    return exceedsHoopSize(
      bounds.width,
      bounds.height,
      toleranceMm: toleranceMm,
    );
  }

  /// Returns `true` when [design]'s visible stitch bounds (accounting for
  /// hoop placement offsets) exceed this machine's hoop bounds.
  bool exceedsHoop(EmbroideryDesign design, {double toleranceMm = 0.05}) {
    final b = design.bounds;
    if (b.isEmpty) return false;
    final halfW = b.width * 0.5 + design.offsetXMm.abs();
    final halfH = b.height * 0.5 + design.offsetYMm.abs();
    return halfW > hoopWidthMm * 0.5 + toleranceMm ||
        halfH > hoopHeightMm * 0.5 + toleranceMm;
  }

  MachinePreset copyWith({
    String? id,
    String? name,
    String? brand,
    double? hoopWidthMm,
    double? hoopHeightMm,
    String? exportFormat,
    String? exportFormatVersion,
    String? paletteName,
    double? maxStitchLengthMm,
    int? maxColors,
    bool? isCustom,
  }) {
    return MachinePreset(
      id: id ?? this.id,
      name: name ?? this.name,
      brand: brand ?? this.brand,
      hoopWidthMm: hoopWidthMm ?? this.hoopWidthMm,
      hoopHeightMm: hoopHeightMm ?? this.hoopHeightMm,
      exportFormat: exportFormat ?? this.exportFormat,
      exportFormatVersion: exportFormatVersion ?? this.exportFormatVersion,
      paletteName: paletteName ?? this.paletteName,
      maxStitchLengthMm: maxStitchLengthMm ?? this.maxStitchLengthMm,
      maxColors: maxColors ?? this.maxColors,
      isCustom: isCustom ?? this.isCustom,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is MachinePreset &&
            other.id == id &&
            other.name == name &&
            other.brand == brand &&
            other.hoopWidthMm == hoopWidthMm &&
            other.hoopHeightMm == hoopHeightMm &&
            other.exportFormat == exportFormat &&
            other.exportFormatVersion == exportFormatVersion &&
            other.paletteName == paletteName &&
            other.maxStitchLengthMm == maxStitchLengthMm &&
            other.maxColors == maxColors &&
            other.isCustom == isCustom);
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        brand,
        hoopWidthMm,
        hoopHeightMm,
        exportFormat,
        exportFormatVersion,
        paletteName,
        maxStitchLengthMm,
        maxColors,
        isCustom,
      );
}

/// Built-in embroidery machine presets supported by Open Stitch Studio.
abstract final class MachinePresets {
  static const String brotherSe600Id = 'brother_se600';
  static const String brotherPe800Id = 'brother_pe800';
  static const String brotherSe1900Id = 'brother_se1900';
  static const String customId = 'custom';

  static const MachinePreset brotherSe600 = MachinePreset(
    id: brotherSe600Id,
    name: 'Brother SE600',
    brand: 'Brother',
    hoopWidthMm: 100.0,
    hoopHeightMm: 100.0,
    exportFormat: '.pes',
    exportFormatVersion: '#PES0001',
    paletteName: 'Brother 64',
    maxStitchLengthMm: 12.0,
    maxColors: 64,
  );

  static const MachinePreset brotherPe800 = MachinePreset(
    id: brotherPe800Id,
    name: 'Brother PE800 / PE900',
    brand: 'Brother',
    hoopWidthMm: 130.0,
    hoopHeightMm: 180.0,
    exportFormat: '.pes',
    exportFormatVersion: '#PES0001',
    paletteName: 'Brother 64',
    maxStitchLengthMm: 12.0,
    maxColors: 64,
  );

  static const MachinePreset brotherSe1900 = MachinePreset(
    id: brotherSe1900Id,
    name: 'Brother SE1900 / NQ1700E',
    brand: 'Brother',
    hoopWidthMm: 130.0,
    hoopHeightMm: 180.0,
    exportFormat: '.pes',
    exportFormatVersion: '#PES0001',
    paletteName: 'Brother 64',
    maxStitchLengthMm: 12.0,
    maxColors: 64,
  );

  static const MachinePreset customDefault = MachinePreset(
    id: customId,
    name: 'Custom / Generic',
    brand: 'Generic',
    hoopWidthMm: 100.0,
    hoopHeightMm: 100.0,
    exportFormat: '.pes',
    exportFormatVersion: '#PES0001',
    paletteName: 'Brother 64',
    maxStitchLengthMm: 12.0,
    maxColors: null,
    isCustom: true,
  );

  static const MachinePreset defaultPreset = brotherSe600;

  static const List<MachinePreset> all = [
    brotherSe600,
    brotherPe800,
    brotherSe1900,
    customDefault,
  ];

  /// Resolves a preset by [id], checking [customHoops] first, then built-in
  /// presets, and falling back to [brotherSe600]. For [customId], applies
  /// clamped [customWidthMm] and [customHeightMm] (`40..360 mm`).
  static MachinePreset resolve(
    String? id, {
    double? customWidthMm,
    double? customHeightMm,
    List<CustomHoopPreset> customHoops = const [],
  }) {
    if (id != null) {
      for (final hoop in customHoops) {
        if (hoop.id == id) {
          return hoop.toMachinePreset();
        }
      }
    }
    if (id == customId) {
      return customDefault.copyWith(
        hoopWidthMm: (customWidthMm ?? 100.0).clamp(40.0, 360.0),
        hoopHeightMm: (customHeightMm ?? 100.0).clamp(40.0, 360.0),
      );
    }
    for (final preset in all) {
      if (preset.id == id && !preset.isCustom) {
        return preset;
      }
    }
    return defaultPreset;
  }
}
