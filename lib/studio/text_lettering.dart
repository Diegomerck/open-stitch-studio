import 'dart:math' as math;

import '../src/rust/geom/lettering.dart';
import '../src/rust/model/geometry.dart';

/// Editable text / lettering metadata persisted in `.ostitch` v3 JSON so users
/// can re-edit text strings, style, size, spacing, alignment, and arc curvature
/// later (or convert to plain vector paths at any time).
class StudioTextMeta {
  const StudioTextMeta({
    required this.text,
    this.fontStyle = TextFontStyle.blockSans,
    this.fontSizeMm = 12.0,
    this.letterSpacingMm = 0.8,
    this.alignment = TextAlignment.center,
    this.arcAngleDeg = 0.0,
    this.arcRadiusMm = 40.0,
    this.originX = 0.0,
    this.originY = 0.0,
  });

  final String text;
  final TextFontStyle fontStyle;
  final double fontSizeMm;
  final double letterSpacingMm;
  final TextAlignment alignment;
  final double arcAngleDeg;
  final double arcRadiusMm;
  final double originX;
  final double originY;

  StudioTextMeta copyWith({
    String? text,
    TextFontStyle? fontStyle,
    double? fontSizeMm,
    double? letterSpacingMm,
    TextAlignment? alignment,
    double? arcAngleDeg,
    double? arcRadiusMm,
    double? originX,
    double? originY,
  }) {
    return StudioTextMeta(
      text: text ?? this.text,
      fontStyle: fontStyle ?? this.fontStyle,
      fontSizeMm: (fontSizeMm ?? this.fontSizeMm).clamp(4.0, 80.0),
      letterSpacingMm:
          (letterSpacingMm ?? this.letterSpacingMm).clamp(-2.0, 15.0),
      alignment: alignment ?? this.alignment,
      arcAngleDeg: (arcAngleDeg ?? this.arcAngleDeg).clamp(-180.0, 180.0),
      arcRadiusMm: (arcRadiusMm ?? this.arcRadiusMm).clamp(10.0, 200.0),
      originX: originX ?? this.originX,
      originY: originY ?? this.originY,
    );
  }

  StudioTextMeta translate(double dx, double dy) => copyWith(
        originX: originX + dx,
        originY: originY + dy,
      );

  StudioTextMeta flip({
    required double pivotX,
    required double pivotY,
    required bool horizontal,
  }) =>
      copyWith(
        originX: horizontal ? 2.0 * pivotX - originX : originX,
        originY: horizontal ? originY : 2.0 * pivotY - originY,
        arcAngleDeg: horizontal ? arcAngleDeg : -arcAngleDeg,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'text': text,
        'fontStyle': fontStyle.name,
        'fontSizeMm': fontSizeMm,
        'letterSpacingMm': letterSpacingMm,
        'alignment': alignment.name,
        'arcAngleDeg': arcAngleDeg,
        'arcRadiusMm': arcRadiusMm,
        'originX': originX,
        'originY': originY,
      };

  factory StudioTextMeta.fromJson(Map<String, dynamic> json) {
    T readEnum<T extends Enum>(dynamic raw, List<T> values, T fallback) {
      if (raw is String) {
        for (final v in values) {
          if (v.name == raw) return v;
        }
      }
      return fallback;
    }

    double readNum(dynamic raw, double fallback) {
      if (raw is num && raw.isFinite) return raw.toDouble();
      return fallback;
    }

    return StudioTextMeta(
      text: json['text'] is String ? json['text'] as String : 'TEXT',
      fontStyle: readEnum(
        json['fontStyle'],
        TextFontStyle.values,
        TextFontStyle.blockSans,
      ),
      fontSizeMm: readNum(json['fontSizeMm'], 12.0).clamp(4.0, 80.0),
      letterSpacingMm: readNum(json['letterSpacingMm'], 0.8).clamp(-2.0, 15.0),
      alignment: readEnum(
        json['alignment'],
        TextAlignment.values,
        TextAlignment.center,
      ),
      arcAngleDeg: readNum(json['arcAngleDeg'], 0.0).clamp(-180.0, 180.0),
      arcRadiusMm: readNum(json['arcRadiusMm'], 40.0).clamp(10.0, 200.0),
      originX: readNum(json['originX'], 0.0),
      originY: readNum(json['originY'], 0.0),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StudioTextMeta &&
          other.text == text &&
          other.fontStyle == fontStyle &&
          other.fontSizeMm == fontSizeMm &&
          other.letterSpacingMm == letterSpacingMm &&
          other.alignment == alignment &&
          other.arcAngleDeg == arcAngleDeg &&
          other.arcRadiusMm == arcRadiusMm &&
          other.originX == originX &&
          other.originY == originY);

  @override
  int get hashCode => Object.hash(
        text,
        fontStyle,
        fontSizeMm,
        letterSpacingMm,
        alignment,
        arcAngleDeg,
        arcRadiusMm,
        originX,
        originY,
      );
}

/// Deterministic pure-Dart fallback glyph polygon generator used by
/// `FakeStudioEngine` in widget tests when the Rust DLL isn't loaded.
List<Polygon2D> generateFallbackTextPolygons({
  required String text,
  required TextFontStyle fontStyle,
  required double fontSizeMm,
  required double letterSpacingMm,
  required TextAlignment alignment,
  required double arcAngleDeg,
  required double arcRadiusMm,
  required double originX,
  required double originY,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];

  final size = fontSizeMm.clamp(4.0, 80.0);
  final spacing = letterSpacingMm.clamp(-2.0, 15.0);
  final arcAngle = arcAngleDeg.clamp(-180.0, 180.0);
  final arcRadius = arcRadiusMm.clamp(10.0, 200.0);
  final useArc = arcAngle.abs() >= 0.5;
  final lineHeight = size * 1.35;
  final glyphWFactor = switch (fontStyle) {
    TextFontStyle.blockBold => 0.68,
    TextFontStyle.serif => 0.58,
    TextFontStyle.blockSans => 0.60,
  };

  Point2D warp(double x, double y) {
    if (!useArc) return Point2D(x: originX + x, y: originY + y);
    final kappa = (arcAngle / 90.0) / arcRadius;
    final rCurv = math.max(8.0, math.max(size * 1.15, 1.0 / kappa.abs()));
    final theta = (x / rCurv).clamp(-math.pi * 0.98, math.pi * 0.98);
    if (arcAngle > 0) {
      final r = math.max(1.0, rCurv - y);
      return Point2D(
        x: originX + r * math.sin(theta),
        y: originY + rCurv - r * math.cos(theta),
      );
    }
    final r = math.max(1.0, rCurv + y);
    return Point2D(
      x: originX + r * math.sin(theta),
      y: originY - rCurv + r * math.cos(theta),
    );
  }

  final out = <Polygon2D>[];
  final lines = text.split('\n');
  for (var li = 0; li < lines.length; li++) {
    final line = lines[li];
    if (line.isEmpty) continue;
    final step = size * glyphWFactor + spacing;
    final totalW = line.length * size * glyphWFactor +
        math.max(0, line.length - 1) * spacing;
    var cursorX = switch (alignment) {
      TextAlignment.left => 0.0,
      TextAlignment.center => -totalW * 0.5,
      TextAlignment.right => -totalW,
    };
    final baselineY = li * lineHeight;

    for (var ci = 0; ci < line.length; ci++) {
      final ch = line[ci];
      if (ch != ' ') {
        final w = size * glyphWFactor * 0.85;
        final h = size;
        final pts = <Point2D>[
          warp(cursorX, baselineY - h),
          warp(cursorX + w, baselineY - h),
          warp(cursorX + w, baselineY),
          warp(cursorX, baselineY),
        ];
        final isHoleGlyph =
            ch == 'O' || ch == 'o' || ch == 'A' || ch == '0' || ch == 'B';
        final holes = isHoleGlyph
            ? [
                Ring2D(
                  points: [
                    warp(cursorX + w * 0.25, baselineY - h * 0.75),
                    warp(cursorX + w * 0.25, baselineY - h * 0.25),
                    warp(cursorX + w * 0.75, baselineY - h * 0.25),
                    warp(cursorX + w * 0.75, baselineY - h * 0.75),
                  ],
                ),
              ]
            : const <Ring2D>[];
        out.add(Polygon2D(
          outer: pts,
          holes: holes,
          areaMm2: isHoleGlyph ? w * h * 0.75 : w * h,
        ));
      }
      cursorX += step;
    }
  }
  return out;
}
