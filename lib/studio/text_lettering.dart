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
    this.pathObjectId,
    this.pathStartOffsetMm = 0.0,
    this.flipPathSide = false,
    this.customFontName,
    this.customFontPath,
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
  final String? pathObjectId;
  final double pathStartOffsetMm;
  final bool flipPathSide;
  final String? customFontName;
  final String? customFontPath;

  static const Object _unsetMeta = Object();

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
    Object? pathObjectId = _unsetMeta,
    double? pathStartOffsetMm,
    bool? flipPathSide,
    Object? customFontName = _unsetMeta,
    Object? customFontPath = _unsetMeta,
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
      pathObjectId: identical(pathObjectId, _unsetMeta)
          ? this.pathObjectId
          : pathObjectId as String?,
      pathStartOffsetMm:
          (pathStartOffsetMm ?? this.pathStartOffsetMm).clamp(0.0, 400.0),
      flipPathSide: flipPathSide ?? this.flipPathSide,
      customFontName: identical(customFontName, _unsetMeta)
          ? this.customFontName
          : customFontName as String?,
      customFontPath: identical(customFontPath, _unsetMeta)
          ? this.customFontPath
          : customFontPath as String?,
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
        if (pathObjectId != null) 'pathObjectId': pathObjectId,
        if (pathStartOffsetMm.abs() > 1e-4)
          'pathStartOffsetMm': pathStartOffsetMm,
        if (flipPathSide) 'flipPathSide': flipPathSide,
        if (customFontName != null) 'customFontName': customFontName,
        if (customFontPath != null) 'customFontPath': customFontPath,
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
      pathObjectId: json['pathObjectId'] is String
          ? json['pathObjectId'] as String
          : null,
      pathStartOffsetMm: readNum(json['pathStartOffsetMm'], 0.0).clamp(0.0, 400.0),
      flipPathSide:
          json['flipPathSide'] is bool ? json['flipPathSide'] as bool : false,
      customFontName: json['customFontName'] is String
          ? json['customFontName'] as String
          : null,
      customFontPath: json['customFontPath'] is String
          ? json['customFontPath'] as String
          : null,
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

/// Warps straight glyph [polygons] (laid out around `y = 0` baseline) along
/// an arbitrary [pathPoints] polyline using cumulative arc-length sampling and
/// local tangent/normal frames. Preserves interior counter holes.
List<Polygon2D> warpPolygonsOntoPath(
  List<Polygon2D> polygons,
  List<Point2D> pathPoints, {
  double startOffsetMm = 0.0,
  bool flipSide = false,
  double originX = 0.0,
  double originY = 0.0,
}) {
  if (polygons.isEmpty || pathPoints.length < 2) return polygons;

  final cumLen = <double>[0.0];
  for (var i = 1; i < pathPoints.length; i++) {
    final dx = pathPoints[i].x - pathPoints[i - 1].x;
    final dy = pathPoints[i].y - pathPoints[i - 1].y;
    cumLen.add(cumLen.last + math.sqrt(dx * dx + dy * dy));
  }
  final totalLen = cumLen.last;
  if (totalLen <= 1e-4) return polygons;

  var minGx = double.infinity;
  for (final poly in polygons) {
    for (final p in poly.outer) {
      if (p.x - originX < minGx) minGx = p.x - originX;
    }
  }
  if (!minGx.isFinite) minGx = 0.0;

  (Point2D pos, double tx, double ty) sampleAt(double s) {
    final clamped = s.clamp(0.0, totalLen);
    var seg = 0;
    while (seg < cumLen.length - 2 && cumLen[seg + 1] < clamped) {
      seg++;
    }
    final a = pathPoints[seg];
    final b = pathPoints[seg + 1];
    final segLen = math.max(1e-6, cumLen[seg + 1] - cumLen[seg]);
    final frac = ((clamped - cumLen[seg]) / segLen).clamp(0.0, 1.0);
    final tx = (b.x - a.x) / segLen;
    final ty = (b.y - a.y) / segLen;
    return (
      Point2D(x: a.x + (b.x - a.x) * frac, y: a.y + (b.y - a.y) * frac),
      tx,
      ty,
    );
  }

  Point2D mapPt(Point2D p) {
    final localX = (p.x - originX) - minGx;
    final localY = p.y - originY;
    final s = startOffsetMm + localX;
    final (pos, tx, ty) = sampleAt(s);
    final nx = flipSide ? ty : -ty;
    final ny = flipSide ? -tx : tx;
    final yOffset = flipSide ? -localY : localY;
    return Point2D(
      x: pos.x + nx * yOffset,
      y: pos.y + ny * yOffset,
    );
  }

  return polygons
      .map(
        (poly) => Polygon2D(
          outer: poly.outer.map(mapPt).toList(growable: false),
          holes: poly.holes
              .map(
                (h) => Ring2D(
                  points: h.points.map(mapPt).toList(growable: false),
                ),
              )
              .toList(growable: false),
          areaMm2: poly.areaMm2,
        ),
      )
      .toList(growable: false);
}
